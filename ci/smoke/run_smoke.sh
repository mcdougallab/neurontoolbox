#!/usr/bin/env bash
# Smoke-test a staged toolbox bundle WITHOUT MATLAB.
#
# Compiles source/neuron_api.cpp against a stub mex.h plus a tiny mock of the
# mx/mex runtime, then, in an empty environment, loads the bundled libnrniv
# the same way neuron.launch() does (NRN_LIBNRNIV, NRN_LIBMODLREG, NEURONHOME)
# and runs a Hodgkin-Huxley soma. Passes if the soma spikes.
#
# Usage: ci/smoke/run_smoke.sh <bundle dir, e.g. stage/nrn/glnxa64> <neuronapi.h include dir>
set -euo pipefail
bundle=$(cd "$1" && pwd)
nrn_include=$2
here=$(cd "$(dirname "$0")" && pwd)
src=$here/../../source
work=$(mktemp -d)

g++ -std=c++17 -fPIC -DMATLAB_MEX_FILE -I"$here" -I"$nrn_include" -c "$src/neuron_api.cpp" -o "$work/neuron_api.o"
g++ -std=c++17 -I"$here" -c "$here/mock_mex.cpp" -o "$work/mock_mex.o"
g++ -static-libstdc++ "$work/neuron_api.o" "$work/mock_mex.o" -ldl -o "$work/mexdriver"

out=$(env -i \
  NRN_LIBNRNIV="$bundle/lib/libnrniv.so" \
  NRN_LIBMODLREG="$bundle/lib/libmodlreg.so" \
  NEURONHOME="$bundle/share/nrn" \
  HOC_LIBRARY_PATH="$bundle/share/nrn/lib/hoc" \
  "$work/mexdriver" \
  'load_file("stdrun.hoc")' 'create soma' 'access soma' \
  'soma { L = 20 diam = 20 insert hh }' \
  'objref ic' 'ic = new IClamp(0.5)' 'ic.del = 5' 'ic.dur = 1' 'ic.amp = 0.5' \
  'tstop = 25' 'peak = -1e9' \
  'proc advance() { fadvance() if (v(0.5) > peak) peak = v(0.5) }' \
  'run()' 'print "neuronhome: ", neuronhome()')
echo "$out"
peak=$(echo "$out" | sed -n 's/^peak (read back through nrn_get_value) = //p')
python3 -c "import sys; p = float(sys.argv[1]); sys.exit(0 if p > 0 else f'no spike: peak {p} mV')" "$peak"
echo "smoke test passed: peak $peak mV"
