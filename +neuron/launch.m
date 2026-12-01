function n = launch()
% Start a NEURON session.
%   n = neuron.launch()
%
% A packaged toolbox (the File Exchange .mltbx, which is also what MATLAB
% Online installs) carries its own NEURON under nrn/<arch>/. When that folder
% exists, the MEX loads that NEURON instead of a locally installed one.
% Set NRN_LIBNRNIV before calling launch() to use a different libnrniv.
    use_bundled_neuron();
    neuron_api();

    n = neuron.Session.instance();
end

function use_bundled_neuron()
    if ~isempty(getenv('NRN_LIBNRNIV'))
        return  % explicit override wins
    end
    toolbox_root = fileparts(fileparts(mfilename('fullpath')));
    bundle = fullfile(toolbox_root, 'nrn', computer('arch'));
    if ~isfolder(bundle)
        return  % no bundle (git checkout + install.sh): behave as before
    end
    if ismac
        ext = '.dylib';
    elseif ispc
        ext = '.dll';
    else
        ext = '.so';
    end
    lib_dir = fullfile(bundle, 'lib');
    nrn_home = fullfile(bundle, 'share', 'nrn');
    % neuron_api reads these two when it first loads NEURON.
    setenv('NRN_LIBNRNIV', fullfile(lib_dir, ['libnrniv' ext]));
    setenv('NRN_LIBMODLREG', fullfile(lib_dir, ['libmodlreg' ext]));
    % Without these NEURON looks for stdrun.hoc etc. at the path baked into
    % the wheel at build time, and load_file("stdrun.hoc") fails.
    setenv('NEURONHOME', nrn_home);
    setenv('HOC_LIBRARY_PATH', fullfile(nrn_home, 'lib', 'hoc'));
end
