function plan = buildfile
import matlab.buildtool.tasks.MexTask
import matlab.buildtool.tasks.CleanTask

plan = buildplan(localfunctions);

% Add a task to delete outputs and traces
plan("clean") = CleanTask;

% Build the neuron_api MEX file from C++ source
cppSource = ["source/neuron_api.cpp"];
mexOptions = ["COMPFLAGS=$COMPFLAGS /std:c++17"...
    "-Itoolbox/nrn/include/"];
plan("mex") = MexTask.forEachFile(cppSource, "toolbox/", ...
    Options=mexOptions);

% The mex task needs the NEURON headers/libs from the wheel.
plan("mex").Dependencies = "libmodelreg";
end


function libmodelregTask(~)
% Compile libmodelreg
status = system("cc -shared -fPIC -o ./toolbox/libmodelreg.so ./source/modl_reg.c");
end


function downloadNeuronTask(context)
% Download the NEURON wheel from PyPI and extract its bin, include, lib
% and share folders into toolbox/nrn (Linux only).

if ~strcmp(computer("arch"), "glnxa64")
    error("downloadNeuron:UnsupportedPlatform", ...
        "This task only supports Linux (glnxa64); detected '%s'.", ...
        computer("arch"));
end

% Change these to use a different NEURON release or Python ABI.
neuronVersion = "9.0.2";
pythonVersion = "3.14";

root = context.Plan.RootFolder;
addpath(fullfile(root, "buildutils"));
pathCleanup = onCleanup(@() rmpath(fullfile(root, "buildutils")));

workDir = string(tempname);
mkdir(workDir);
workCleanup = onCleanup(@() rmdir(workDir, "s"));

% PyPIClient picks the manylinux wheel for this machine and verifies its
% sha256 digest.
client = PyPIClient("neuron", RepoUrl = "https://mw-python-repository.mathworks.com/artifactory/api/pypi/pypi-repos/simple");
wheelFile = client.download(Version=neuronVersion, ...
    PythonVersion=pythonVersion, Destination=workDir);

% Wheels are zip archives; give it a .zip name for unzip.
zipFile = fullfile(workDir, "neuron.zip");
movefile(wheelFile, zipFile);
extractDir = fullfile(workDir, "extracted");
unzip(zipFile, extractDir);

% The NEURON wheel ships its native tree under neuron/.data.
dataDir = fullfile(extractDir, "neuron", ".data");
if ~isfolder(dataDir)
    error("downloadNeuron:LayoutError", ...
        "Could not find 'neuron/.data' in %s.", wheelFile);
end

destDir = fullfile(root, "toolbox", "nrn");
if ~isfolder(destDir)
    mkdir(destDir);
end
for name = ["bin", "include", "lib", "share"]
    src = fullfile(dataDir, name);
    if isfolder(src)
        copyfile(src, fullfile(destDir, name), "f");
    end
end

fprintf(" => NEURON %s extracted to %s\n", neuronVersion, destDir);
end
