function smoke_toolbox()
% Fail unless the staged toolbox runs a Hodgkin-Huxley action potential with
% its bundled NEURON. Run from inside the staged folder:
%   cd stage; addpath(pwd); smoke_toolbox
    fprintf("MEX: %s\n", which("neuron_api"));
    bundle = fullfile(fileparts(which("neuron_api")), "nrn", computer("arch"));
    assert(isfolder(bundle), "no bundled NEURON at %s", bundle);
    fprintf("Bundled NEURON: %s\n", fileread(fullfile(bundle, "SOURCE.txt")));

    n = neuron.launch();
    soma = n.Section("soma");
    soma.L = 20;
    soma.diam = 20;
    soma.insert_mechanism("hh");

    v = n.Vector();
    v.record(soma.ref("v", 0.5));
    ic = n.IClamp(soma, 0.5);
    ic.del = 5;
    ic.dur = 1;
    ic.amp = 0.5;

    n.finitialize(-65);
    while n.t < 25
        n.fadvance();
    end
    peak = max(double(v));
    fprintf("Peak membrane potential: %.2f mV\n", peak);
    assert(peak > 0, "no action potential (peak %.2f mV)", peak);
    disp("smoke test passed");
end
