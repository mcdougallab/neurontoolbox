# Toolbox packaging CI

`.github/workflows/release-toolbox.yml` builds the toolbox with a bundled
NEURON for Linux (also MATLAB Online), Apple silicon Macs and Windows, and
combines them into one `.mltbx`. Pushing a `vX.Y.Z` tag publishes it as a
GitHub release, which File Exchange picks up.

## Switching Windows from neuron-nightly to released NEURON

Windows uses `neuron-nightly` because released NEURON has no Windows wheel
before 9.1.0. Once `pip install neuron==9.1.0` works on Windows, change one
line near the top of the workflow:

```yaml
  NEURON_PIP_WINDOWS: neuron==9.1.0
```

To move every platform to 9.1.0 at the same time, also set
`NEURON_PIP: neuron==9.1.0`. Nothing else changes: `ci/neuron_wheel.py`
finds the files in either package, and each platform's job runs an action
potential with its bundle, so a problem with the new version fails CI
instead of reaching File Exchange.

## Files

- `neuron_wheel.py`: finds NEURON in the pip-installed wheel and copies
  libnrniv, its hoc library and license into `nrn/<arch>/`.
- `stage_toolbox.sh`: assembles the folder that gets packaged.
- `smoke_toolbox.m`: the action potential each platform runs in MATLAB.
- `package_toolbox.m`: writes the `.mltbx`.
- `smoke/`: runs the MEX loader against the Linux bundle without MATLAB.
