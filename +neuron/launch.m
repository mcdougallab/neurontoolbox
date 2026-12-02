function n = launch()
% Start a NEURON session.
%   n = neuron.launch()
%
% A packaged toolbox (the File Exchange .mltbx, which is also what MATLAB
% Online installs) carries its own NEURON under nrn/<arch>/. When that folder
% exists, the MEX loads that NEURON instead of a locally installed one.
% Set NRN_LIBNRNIV before starting MATLAB to use a different libnrniv.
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
    if ~isempty(getenv('NRN_LIBNRNIV'))
        return  % explicit override wins
    end
    toolbox_root = fileparts(fileparts(mfilename('fullpath')));
    folder = fullfile(toolbox_root, 'nrn', computer('arch'));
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
