function n = launch()
% Start a NEURON session.
%   n = neuron.launch()
%
% A packaged toolbox (the File Exchange .mltbx, which is also what MATLAB
% Online installs) carries its own NEURON under nrn/<arch>/. When that folder
% exists, the MEX loads that NEURON instead of a locally installed one.
% NRN_LIBNRNIV set before starting MATLAB still overrides it (handled in
% the MEX).
    bundle = bundled_neuron();
    if isempty(bundle)
        neuron_api();  % no bundle (git checkout + install.sh): as before
    else
        % Paths go to the MEX as arguments: it sets NEURONHOME and
        % HOC_LIBRARY_PATH itself, then loads libmodlreg and libnrniv.
        neuron_api('load', bundle.libnrniv, bundle.libmodlreg, bundle.home);
    end

    n = neuron.Session.instance();
end

function bundle = bundled_neuron()
    bundle = [];
    % The bundle sits next to the MEX file, at the toolbox root.
    mex_file = which('neuron_api');
    if isempty(mex_file)
        return
    end
    folder = fullfile(fileparts(mex_file), 'nrn', computer('arch'));
    if ~isfolder(folder)
        return
    end
    if ismac
        ext = '.dylib';
    elseif ispc
        ext = '.dll';
    else
        ext = '.so';
    end
    bundle.libnrniv = fullfile(folder, 'lib', ['libnrniv' ext]);
    bundle.libmodlreg = fullfile(folder, 'lib', ['libmodlreg' ext]);
    bundle.home = fullfile(folder, 'share', 'nrn');
end
