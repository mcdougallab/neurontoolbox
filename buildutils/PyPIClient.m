classdef PyPIClient
% Minimal client for a PEP 691 simple JSON package index that downloads
% wheels with websave.
%   client = PyPIClient("numpy")
%   client = PyPIClient("numpy", RepoUrl="https://my.mirror/simple")
%   file = client.download()                 % latest release, caller's platform
%   file = client.download(Version="2.4.3", Destination="wheels")
%   file = client.download(PythonVersion="3.14", Platform="win_amd64")
%   versions = client.listVersions()
%   version = client.latestVersion()
%   wheels = client.wheelTable()
% download picks a wheel of the requested (or latest) version for the
% requested (or caller's) platform; without PythonVersion or Abi the
% newest Python and ABI are taken. It errors if no wheel matches and
% checks the sha256 digest published by the index. Dependencies are not
% downloaded.

    properties
        RepoUrl = "https://pypi.org/simple"   % base URL of the simple index
        Package = ""                          % PEP 503 normalized package name
    end
    properties (Hidden)
        PackageData                           % PEP 691 JSON page of the package
    end

    methods
        function obj = PyPIClient(Package, Options)
            % Client for Package on the index at Options.RepoUrl, which
            % defaults to pypi.org and may be any index following the
            % PyPI simple API. Fetches the package metadata.
            arguments
                Package (1,1) string
                Options.RepoUrl (1,1) string = ""
            end
            obj.Package = PyPIClient.normalizeName(Package);
            if Options.RepoUrl ~= ""
                obj.RepoUrl = Options.RepoUrl;
            end

            pageUrl = obj.RepoUrl + "/" + obj.Package + "/";
            wOptions = weboptions(Timeout=30, ContentType="json", ...
                HeaderFields=["Accept", "application/vnd.pypi.simple.v1+json"]);
            try
                obj.PackageData = webread(pageUrl, wOptions);
            catch err
                error("PyPIClient:NotFound", ...
                    "Could not fetch the index page of ""%s"" (%s): %s", ...
                    obj.Package, pageUrl, err.message);
            end
        end

        function versions = listVersions(obj)
            % Versions of the package from PackageData.versions, unique
            % and sorted oldest first by PEP 440. Indexes without the
            % versions key (PEP 700) fall back to the file names.
            arguments
                obj (1,1) PyPIClient
            end
            if isfield(obj.PackageData, "versions") && ~isempty(obj.PackageData.versions)
                parsed = arrayfun(@PyPIClient.parseVersion, ...
                    string(obj.PackageData.versions), UniformOutput=false);
                parsed = PyPIClient.sortVersions(parsed(~cellfun(@isempty, parsed)));
            else
                parsed = obj.releases();
            end
            versions = string(cellfun(@(v) v.text, parsed, UniformOutput=false));
        end

        function version = latestVersion(obj)
            % Latest release of the package as a string: the newest
            % version of listVersions that is not a pre-release, or the
            % newest version if there are only pre-releases.
            arguments
                obj (1,1) PyPIClient
            end
            versions = obj.listVersions();
            if isempty(versions)
                error("PyPIClient:NoFiles", "No releases published for ""%s"".", obj.Package);
            end
            isPrerelease = arrayfun(@(v) PyPIClient.parseVersion(v).isPrerelease, versions);
            if all(isPrerelease)
                version = versions(end);
            else
                % listVersions is sorted oldest first.
                version = versions(find(~isPrerelease, 1, "last"));
            end
        end

        function [wheels, fileIndex] = wheelTable(obj)
            % Table of the wheel files of the package, one row per wheel
            % in PackageData.files, with the fields of the file name
            % {Distribution}-{Version}(-{BuildTag})?-{PythonTag}-{AbiTag}-{PlatformTag}.whl
            % Compressed tag sets such as "py2.py3" are kept as written.
            % BuildTag is "" when absent; names with too few or too many
            % fields are skipped. fileIndex(k) is the index of row k in
            % PackageData.files.
            arguments
                obj (1,1) PyPIClient
            end
            names = [obj.files().filename]';
            fileIndex = find(endsWith(names, ".whl"));

            fields = strings(numel(fileIndex), 6);
            valid = false(numel(fileIndex), 1);
            for k = 1:numel(fileIndex)
                name = names(fileIndex(k));
                parts = split(extractBefore(name, strlength(name) - 3), "-")';
                if numel(parts) == 5
                    parts = [parts(1:2), "", parts(3:5)];
                end
                if numel(parts) == 6
                    fields(k, :) = parts;
                    valid(k) = true;
                end
            end
            fileIndex = fileIndex(valid);
            wheels = array2table(fields(valid, :), VariableNames=["Distribution", ...
                "Version", "BuildTag", "PythonTag", "AbiTag", "PlatformTag"]);
        end

        function wheelFile = download(obj, options)
            % Download a wheel of the package into options.Destination
            % (default: the current folder, created if needed), verify its
            % sha256 digest and return its path. The wheel is chosen by
            % hasWheel from
            %   Platform       default: the platform tags of the caller
            %   Version        default: latestVersion()
            %   PythonVersion  e.g. "3.14" or "cp314"; default: newest
            %   Abi            e.g. "cp314" or "abi3"; default: newest
            % Errors if no wheel matches.
            arguments
                obj (1,1) PyPIClient
                options.Version (1,1) string = ""
                options.Platform (1,:) string = PyPIClient.detectPlatforms()
                options.PythonVersion (1,1) string = ""
                options.Abi (1,1) string = ""
                options.Destination (1,1) string = pwd
            end
            version = options.Version;
            if version == ""
                version = obj.latestVersion();
            end

            [~, index] = obj.hasWheel(version, options.Platform, ...
                options.PythonVersion, options.Abi);
            if isempty(index)
                target = "any Python";
                if options.PythonVersion ~= ""
                    target = "Python " + options.PythonVersion;
                end
                if options.Abi ~= ""
                    target = target + ", ABI " + options.Abi;
                end
                error("PyPIClient:NoWheel", "No wheel of ""%s"" %s for %s on %s.", ...
                    obj.Package, version, target, options.Platform(1));
            end
            % hasWheel lists the most preferred wheel first.
            files = obj.files();
            dist = files(index(1));
            fprintf(" => %s %s: %s\n", obj.Package, version, dist.filename);
            if dist.sha256 == ""
                error("PyPIClient:NoHash", ...
                    "The index publishes no sha256 digest for %s.", dist.filename);
            end

            % Download into a fresh, private folder and only move the
            % wheel to the destination once its digest is verified.
            downloadDir = string(tempname);
            mkdir(downloadDir);
            cleanup = onCleanup(@() rmdir(downloadDir, "s"));
            tempFile = string(websave(fullfile(downloadDir, dist.filename), ...
                dist.url, weboptions(Timeout=300)));
            actual = PyPIClient.sha256(tempFile);
            if actual ~= dist.sha256
                error("PyPIClient:HashMismatch", ...
                    "sha256 mismatch for %s: expected %s, got %s.", ...
                    dist.filename, dist.sha256, actual);
            end

            if ~isfolder(options.Destination)
                mkdir(options.Destination);
            end
            wheelFile = fullfile(options.Destination, dist.filename);
            movefile(tempFile, wheelFile, "f");
            fprintf(" => Saved %s\n", wheelFile);
        end
    end

    methods (Access = private)
        function [names, index] = hasWheel(obj, Version, Platform, PythonVersion, Abi)
            % File names of the wheels in the wheel table matching
            % Version (PEP 440 equality), one of the Platform tags
            % (default: the caller's; "any" wheels match every platform),
            % PythonVersion ("3.14", "cp314"; "" for any, the default) and
            % Abi ("cp314", "abi3"; "" for any, the default), and their
            % indices in PackageData.files, most preferred first: the
            % best supported tag for PythonVersion, or the newest Python
            % and ABI if PythonVersion is "". With PythonVersion,
            % requires-python must admit it. Both outputs are empty ([])
            % if no wheel matches.
            arguments
                obj (1,1) PyPIClient
                Version (1,1) string
                Platform (1,:) string = PyPIClient.detectPlatforms()
                PythonVersion (1,1) string = ""
                Abi (1,1) string = ""
            end
            [wheels, fileIndex] = obj.wheelTable();
            files = obj.files();
            python = PyPIClient.normalizePythonVersion(PythonVersion);
            abi = lower(Abi);
            if python ~= ""
                supported = PyPIClient.supportedTags(python, Platform);
                pyVersion = PyPIClient.parseVersion(python);
            end

            rank = inf(height(wheels), 1);
            for k = 1:height(wheels)
                row = wheels(k, :);
                file = files(fileIndex(k));
                if ~PyPIClient.hasVersion(Version, row.Version)
                    continue
                end
                if abi ~= "" && ~any(split(row.AbiTag, ".") == abi)
                    continue
                end
                if python == ""
                    rank(k) = PyPIClient.anyPythonRank(row, Platform);
                elseif PyPIClient.satisfies(pyVersion, file.requires_python)
                    [~, tags] = PyPIClient.parseFilename(file.filename);
                    rank(k) = min([inf; find(ismember(supported, tags))]);
                end
            end
            [rank, order] = sort(rank);
            index = fileIndex(order(isfinite(rank)));
            names = [];
            if isempty(index)
                index = [];
            else
                names = [files(index).filename]';
            end
        end

        function [versions, yanked] = releases(obj)
            % Parsed versions of the package, unique and oldest first, and
            % whether all files of each version are yanked.
            files = obj.files();
            versions = arrayfun(@(f) PyPIClient.fileVersion(f.filename), files, ...
                UniformOutput=false);
            valid = ~cellfun(@isempty, versions);
            versions = versions(valid);
            fileYanked = [files(valid).yanked]';
            if isempty(versions)
                error("PyPIClient:NoFiles", "No releases published for ""%s"".", obj.Package);
            end
            [versions, release] = PyPIClient.sortVersions(versions);
            yanked = accumarray(release, fileYanked, [], @all);
        end

        function files = files(obj)
            % File entries of PackageData as a struct array with fields
            % filename, url (absolute), sha256, requires_python and yanked.
            entries = obj.PackageData.files;
            if isstruct(entries)
                entries = num2cell(entries);
            end
            files = repmat(struct("filename", "", "url", "", "sha256", "", ...
                "requires_python", "", "yanked", false), numel(entries), 1);
            base = java.net.URI(obj.RepoUrl + "/" + obj.Package + "/");
            for k = 1:numel(entries)
                e = entries{k};
                files(k).filename = string(e.filename);
                % URLs may be relative to the index page.
                url = string(base.resolve(e.url).toString());
                files(k).url = extractBefore(url + "#", "#");
                if isfield(e, "hashes") && isfield(e.hashes, "sha256")
                    files(k).sha256 = lower(string(e.hashes.sha256));
                end
                if isfield(e, "requires_python") && ~isempty(e.requires_python)
                    files(k).requires_python = string(e.requires_python);
                end
                % yanked is true or a reason string when yanked.
                if isfield(e, "yanked")
                    files(k).yanked = ~islogical(e.yanked) || e.yanked;
                end
            end
        end
    end

    methods (Static, Access = private)
        function name = wheelFileName(row)
            % File name of a row of wheelTable.
            fields = [row.Distribution, row.Version, row.BuildTag, ...
                row.PythonTag, row.AbiTag, row.PlatformTag];
            name = join(fields(fields ~= ""), "-") + ".whl";
        end

        function tf = hasVersion(version, versions)
            % True if version is in the string array versions, comparing
            % by PEP 440 equality, e.g. "1.0" matches "1.0.0" and
            % "2.0rc1" matches "2.0.rc1". Invalid entries never match.
            %   PyPIClient.hasVersion("2.4.3", client.listVersions())
            arguments
                version (1,1) string
                versions string
            end
            target = PyPIClient.parseVersion(version);
            if isempty(target)
                error("PyPIClient:InvalidVersion", "Invalid version ""%s"".", version);
            end
            tf = false;
            for candidate = versions(:)'
                v = PyPIClient.parseVersion(candidate);
                if ~isempty(v) && PyPIClient.compareVersions(v, target) == 0
                    tf = true;
                    return
                end
            end
        end

        function name = normalizeName(package)
            % PEP 503 project name normalization.
            name = lower(regexprep(package, "[-_.]+", "-"));
        end

        function version = detectPythonVersion()
            % Version of the Python interpreter on the path, "" if there
            % is none.
            if ispc
                python = "python";
            else
                python = "python3";
            end
            [status, out] = system(python + " --version");
            token = regexp(string(out), "Python (\d+\.\d+\S*)", "tokens", "once");
            version = "";
            if status == 0 && ~isempty(token)
                version = token(1);
            end
        end

        function version = normalizePythonVersion(text)
            % Python version as "X.Y" or "X.Y.Z" from "3.14", "3.14.2",
            % "cp314", "py314" or "314"; "" stays "".
            text = lower(strtrim(text));
            version = text;
            if text == "" || ~isempty(regexp(text, "^\d+\.\d+(\.\d+)?$", "once"))
                return
            end
            token = regexp(text, "^(?:cp|py)?(\d)(\d+)$", "tokens", "once");
            if isempty(token)
                error("PyPIClient:InvalidPythonVersion", ...
                    "Invalid Python version ""%s""; use e.g. ""3.14"" or ""cp314"".", text);
            end
            version = token(1) + "." + token(2);
        end

        function rank = anyPythonRank(row, platforms)
            % Preference of a wheelTable row when any Python version is
            % acceptable, lower is better: by the first matching platform
            % tag ("any" last), then the newest Python tag, then the
            % newest ABI tag. inf if no platform tag matches.
            tags = split(row.PlatformTag, ".");
            platformRank = min([inf; find(ismember(platforms, tags))']);
            if any(tags == "any")
                platformRank = min(platformRank, numel(platforms) + 1);
            end
            pythonScore = max(arrayfun(@PyPIClient.tagScore, split(row.PythonTag, ".")));
            abiScore = max(arrayfun(@PyPIClient.tagScore, split(row.AbiTag, ".")));
            rank = platformRank * 1e6 - pythonScore * 1e3 - abiScore;
        end

        function score = tagScore(tag)
            % Recency of a Python or ABI tag, higher is newer:
            % cp314 -> 314, cp314t -> 313.5, py3 and abi3 -> 300, none -> 0.
            score = 0;
            d = regexp(tag, "^[a-z]+?(\d)(\d*)(t?)$", "tokens", "once");
            if ~isempty(d)
                score = 100 * str2double(d(1)) + max(0, str2double(d(2))) - 0.5 * (d(3) == "t");
            end
        end

        function platforms = detectPlatforms()
            % Platform tags of the machine MATLAB runs on, most preferred
            % first, following the order of packaging.tags.
            switch computer("arch")
                case "glnxa64"
                    platforms = PyPIClient.linuxPlatforms("x86_64");
                case "maca64"
                    platforms = PyPIClient.macPlatforms("arm64", ["arm64", "universal2"]);
                case "maci64"
                    platforms = PyPIClient.macPlatforms("x86_64", ...
                        ["x86_64", "intel", "fat64", "fat32", "universal2", "universal"]);
                case "win64"
                    platforms = "win_amd64";
                otherwise
                    error("PyPIClient:UnknownPlatform", ...
                        "Unsupported architecture %s; pass Platform explicitly.", computer("arch"));
            end
        end

        function platforms = linuxPlatforms(arch)
            % manylinux tags down to glibc 2.5, then linux_<arch>.
            [status, out] = system("getconf GNU_LIBC_VERSION");
            token = regexp(string(out), "(\d+)\.(\d+)", "tokens", "once");
            glibcMinor = 17;
            if status == 0 && ~isempty(token)
                glibcMinor = str2double(token(2));
            end
            legacy = dictionary([17 12 5], ["manylinux2014" "manylinux2010" "manylinux1"]);
            platforms = strings(1, 0);
            for minor = glibcMinor:-1:5
                platforms(end+1) = sprintf("manylinux_2_%d_%s", minor, arch); %#ok<AGROW>
                if isKey(legacy, minor)
                    platforms(end+1) = legacy(minor) + "_" + arch; %#ok<AGROW>
                end
            end
            platforms(end+1) = "linux_" + arch;
        end

        function platforms = macPlatforms(arch, formats)
            % macosx tags for the running macOS release and older ones.
            [~, out] = system("sw_vers -productVersion");
            current = str2double(split(strtrim(string(out)), "."));
            versions = zeros(0, 2);
            for major = current(1):-1:11
                versions(end+1, :) = [major, 0]; %#ok<AGROW>
            end
            versions = [versions; repmat(10, 13, 1), (16:-1:4)'];
            platforms = strings(1, 0);
            for row = versions'
                for f = formats
                    % Before macOS 11 Apple silicon only ran universal2.
                    if arch == "arm64" && row(1) == 10 && f ~= "universal2"
                        continue
                    end
                    platforms(end+1) = sprintf("macosx_%d_%d_%s", row(1), row(2), f); %#ok<AGROW>
                end
            end
        end

        function tags = supportedTags(pythonVersion, platforms)
            % Wheel tags a CPython of pythonVersion supports on platforms,
            % most preferred first, following packaging.tags.sys_tags.
            release = str2double(split(pythonVersion, "."));
            major = release(1);
            minor = release(2);
            cp = sprintf("cp%d%d", major, minor);
            % Interpreter-abi pairs used with each platform.
            pairs = [cp + "-" + cp; cp + "-abi3"; cp + "-none"];
            pairs = [pairs; compose("cp%d%d-abi3", major, (minor-1:-1:2)')];
            pairs = [pairs; sprintf("py%d%d-none", major, minor); sprintf("py%d-none", major)];
            pairs = [pairs; compose("py%d%d-none", major, (minor-1:-1:0)')];
            tags = reshape((pairs + "-" + platforms)', [], 1);
            % Pure Python wheels come last.
            anyPairs = [cp + "-none"; sprintf("py%d%d-none", major, minor); ...
                sprintf("py%d-none", major); compose("py%d%d-none", major, (minor-1:-1:0)')];
            tags = [tags; anyPairs + "-any"];
        end

        function [version, tags] = parseFilename(filename)
            % Version and expanded tag set of a wheel file name, e.g.
            % pkg-1.0-cp312-cp312-manylinux_2_17_x86_64.manylinux2014_x86_64.whl
            % version is empty if the name is not a valid wheel name.
            tags = strings(0, 1);
            version = [];
            parts = split(extractBefore(filename + "", strlength(filename) - 3), "-");
            if ~endsWith(filename, ".whl") || ~ismember(numel(parts), [5, 6])
                return
            end
            [pys, abis, plats] = deal(split(parts(end-2), "."), ...
                split(parts(end-1), "."), split(parts(end), "."));
            for p = pys'
                for a = abis'
                    tags = [tags; p + "-" + a + "-" + plats]; %#ok<AGROW>
                end
            end
            version = PyPIClient.parseVersion(parts(2));
        end

        function version = fileVersion(filename)
            % Version of a wheel or sdist file name, [] if not parseable.
            if endsWith(filename, ".whl")
                version = PyPIClient.parseFilename(filename);
                return
            end
            stem = regexprep(filename, "\.(tar\.gz|tar\.bz2|tar\.xz|zip)$", "");
            % The version follows the last hyphen of name-version.
            token = regexp(stem, "-([^-]+)$", "tokens", "once");
            version = [];
            if stem ~= filename && ~isempty(token)
                version = PyPIClient.parseVersion(token(1));
            end
        end

        function v = parseVersion(text)
            % Parse a PEP 440 version into a struct with fields text,
            % epoch, release, pre ([phase number], phase a=0 b=1 rc=2),
            % post, dev and isPrerelease. Returns [] if text is invalid.
            % MATLAB drops named tokens nested in optional groups, so each
            % segment is a top-level token split further below.
            pattern = "^v?(?<epoch>\d+!)?(?<release>\d+(?:\.\d+)*)" + ...
                "(?<pre>[-_.]?(?:alpha|beta|preview|pre|rc|a|b|c)[-_.]?\d*)?" + ...
                "(?<post>-\d+|[-_.]?(?:post|rev|r)[-_.]?\d*)?" + ...
                "(?<dev>[-_.]?dev[-_.]?\d*)?" + ...
                "(?<local>\+[a-z0-9]+(?:[-_.][a-z0-9]+)*)?$";
            t = regexp(lower(strtrim(string(text))), pattern, "names", "once");
            if isempty(t)
                v = [];
                return
            end
            % Implicit numbers, as in 1.0a or 1.0.post, are zero.
            number = @(s) max(0, str2double(regexp(s, "\d+", "match", "once")));
            v.text = string(text);
            v.epoch = number(t.epoch);
            v.release = str2double(split(t.release, "."))';
            v.pre = [];
            if t.pre ~= ""
                label = regexp(t.pre, "[a-z]+", "match", "once");
                phase = find(any(label == ["a" "alpha"; "b" "beta"; "rc" "c"], 2)) - 1;
                if isempty(phase)
                    phase = 2;   % pre and preview
                end
                v.pre = [phase, number(t.pre)];
            end
            v.post = [];
            if t.post ~= ""
                v.post = number(t.post);
            end
            v.dev = [];
            if t.dev ~= ""
                v.dev = number(t.dev);
            end
            v.isPrerelease = ~isempty(v.pre) || ~isempty(v.dev);
        end

        function order = compareVersions(a, b)
            % -1, 0 or 1 as version a sorts before, equal to or after b,
            % following the PEP 440 ordering (local labels ignored).
            n = max(numel(a.release), numel(b.release));
            ka = PyPIClient.versionKey(a, n);
            kb = PyPIClient.versionKey(b, n);
            idx = find(ka ~= kb, 1);
            if isempty(idx)
                order = 0;
            else
                order = sign(ka(idx) - kb(idx));
            end
        end

        function [versions, group] = sortVersions(versions)
            % Unique parsed versions sorted oldest first by PEP 440; equal
            % versions such as "1.0" and "1.0.0" are merged. group(k) is
            % the index in the output of input versions{k}.
            if isempty(versions)
                versions = {};
                group = zeros(0, 1);
                return
            end
            n = max(cellfun(@(v) numel(v.release), versions));
            keys = cell2mat(cellfun(@(v) PyPIClient.versionKey(v, n), versions(:), ...
                UniformOutput=false));
            [~, first, group] = unique(keys, "rows", "sorted");
            versions = versions(first);
        end

        function key = versionKey(v, n)
            release = [v.release, zeros(1, n - numel(v.release))];
            if ~isempty(v.pre)
                pre = v.pre;
            elseif isempty(v.post) && ~isempty(v.dev)
                pre = [-inf, 0];   % 1.0.dev0 sorts before 1.0a0
            else
                pre = [inf, 0];
            end
            post = -inf;
            if ~isempty(v.post)
                post = v.post;
            end
            dev = inf;
            if ~isempty(v.dev)
                dev = v.dev;
            end
            key = [v.epoch, release, pre, post, dev];
        end

        function ok = satisfies(version, specifiers)
            % True if version satisfies a PEP 440 specifier set such as
            % ">=3.8, !=3.9.*, <4". Unparseable clauses are ignored.
            ok = true;
            for clause = strtrim(split(specifiers, ","))'
                t = regexp(clause, "^(?<op>~=|===|==|!=|<=|>=|<|>)\s*(?<ver>\S+)$", "names", "once");
                if clause == "" || isempty(t)
                    continue
                end
                if t.op == "==="
                    ok = ok && version.text == t.ver;
                    continue
                end
                wildcard = endsWith(t.ver, ".*");
                spec = PyPIClient.parseVersion(erase(t.ver, ".*"));
                if isempty(spec)
                    continue
                end
                if wildcard
                    n = numel(spec.release);
                    release = [version.release, zeros(1, n)];
                    match = version.epoch == spec.epoch && isequal(release(1:n), spec.release);
                    if t.op == "=="
                        ok = ok && match;
                    elseif t.op == "!="
                        ok = ok && ~match;
                    end
                    continue
                end
                order = PyPIClient.compareVersions(version, spec);
                switch t.op
                    case "=="
                        ok = ok && order == 0;
                    case "!="
                        ok = ok && order ~= 0;
                    case "<"
                        ok = ok && order < 0;
                    case "<="
                        ok = ok && order <= 0;
                    case ">"
                        ok = ok && order > 0;
                    case ">="
                        ok = ok && order >= 0;
                    case "~="
                        % ~=X.Y.Z means >=X.Y.Z, ==X.Y.*
                        prefix = spec.release(1:max(1, end-1));
                        release = [version.release, zeros(1, numel(prefix))];
                        ok = ok && order >= 0 && isequal(release(1:numel(prefix)), prefix);
                end
                if ~ok
                    return
                end
            end
        end

        function digest = sha256(file)
            fid = fopen(file, "r");
            bytes = fread(fid, inf, "*uint8");
            fclose(fid);
            md = java.security.MessageDigest.getInstance("SHA-256");
            hash = typecast(md.digest(bytes), "uint8");
            digest = string(lower(reshape(dec2hex(hash, 2)', 1, [])));
        end
    end
end
