function package_toolbox(stage_dir, version, output_file)
% Package the staged toolbox folder as a .mltbx for File Exchange.
%   package_toolbox("stage", "1.2.0", "dist/NEURON_Toolbox.mltbx")
%
% File Exchange requires the toolbox version to equal the GitHub release
% version (major.minor.patch, digits only).
    arguments
        stage_dir (1,1) string
        version (1,1) string
        output_file (1,1) string
    end

    % NEVER change this identifier: MATLAB uses it to recognise new versions
    % of the same add-on as upgrades rather than a different toolbox.
    identifier = "b734f8fc-36da-4cde-b07f-50491ae865aa";

    if ~startsWith(stage_dir, "/")
        stage_dir = fullfile(pwd, stage_dir);  % ToolboxOptions wants an absolute folder
    end
    opts = matlab.addons.toolbox.ToolboxOptions(stage_dir, identifier);
    opts.ToolboxName = "NEURON Toolbox for MATLAB";
    opts.ToolboxVersion = version;
    opts.Summary = "MATLAB bindings for the NEURON simulator via the NEURON C API.";
    opts.AuthorName = "McDougal Lab";
    opts.ToolboxMatlabPath = [stage_dir, fullfile(stage_dir, "examples")];
    opts.ToolboxGettingStartedGuide = fullfile(stage_dir, "examples", "example_livescript.mlx");
    opts.OutputFile = output_file;
    % Keep in step with the MATLAB release the MEX is built against in CI.
    opts.MinimumMatlabRelease = "R2024b";
    % The CI bundles NEURON for Linux (also MATLAB Online), Apple silicon
    % Macs and Windows. Without a bundle for its platform (Intel Mac), the
    % toolbox uses a NEURON set up by install.sh, as before.
    % (Maci64 is the struct's name for macOS; there is no "Mac" field.)
    opts.SupportedPlatforms.Glnxa64 = true;
    opts.SupportedPlatforms.MatlabOnline = true;
    opts.SupportedPlatforms.Maci64 = true;
    opts.SupportedPlatforms.Win64 = true;

    [out_dir, ~, ~] = fileparts(output_file);
    if strlength(out_dir) > 0 && ~isfolder(out_dir)
        mkdir(out_dir);
    end
    matlab.addons.toolbox.packageToolbox(opts);
    fprintf("Packaged %s (version %s)\n", output_file, version);
end
