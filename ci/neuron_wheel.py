"""Find NEURON's files in the pip-installed wheel and copy what the toolbox needs.

Works for both PyPI packages that install the `neuron` module: `neuron`
(released) and `neuron-nightly`.

    python ci/neuron_wheel.py locate
        Prints NRN_DATA=<wheel .data folder> and NRN_INCLUDE=<its include
        folder>, for $GITHUB_ENV.

    python ci/neuron_wheel.py bundle <arch> <out> [extra lib ...]
        Copies libnrniv, NEURON's hoc library and its license into
        <out>/nrn/<arch>/, the folder neuron.launch() looks for. Extra files
        (libmodlreg) go next to libnrniv.

find_spec locates the package without importing it, so NEURON never starts.
"""
import importlib.metadata as metadata
import importlib.util
import shutil
import sys
from pathlib import Path

# Where each platform's wheel keeps the library, relative to .data/.
# Windows wheels use bin/nrniv.dll; older Windows layouts use libnrniv.dll.
LIBNRNIV = {
    "glnxa64": ["lib/libnrniv.so"],
    "maca64": ["lib/libnrniv.dylib"],
    "maci64": ["lib/libnrniv.dylib"],
    "win64": ["bin/nrniv.dll", "bin/libnrniv.dll", "lib/libnrniv.dll"],
}


def neuron_package():
    spec = importlib.util.find_spec("neuron")
    if spec is None or spec.origin is None:
        sys.exit("NEURON is not pip-installed")
    return Path(spec.origin).parent


def neuron_distribution():
    names = metadata.packages_distributions().get("neuron", [])
    if not names:
        sys.exit("no distribution provides the neuron module")
    return metadata.distribution(names[0])


def locate():
    data = neuron_package() / ".data"
    for required in ["include/neuronapi.h", "share/nrn/lib/hoc/stdrun.hoc"]:
        if not (data / required).is_file():
            sys.exit(f"missing {required} in {data}")
    print(f"NRN_DATA={data}")
    print(f"NRN_INCLUDE={data / 'include'}")


def bundle(arch, out, extra):
    data = neuron_package() / ".data"
    dest = Path(out) / "nrn" / arch
    found = [rel for rel in LIBNRNIV[arch] if (data / rel).is_file()]
    if not found:
        sys.exit(f"none of {LIBNRNIV[arch]} in {data}")
    lib = Path(found[0])
    # Keep bin/ or lib/: NEURON on Windows finds its share/nrn from bin/.
    (dest / lib.parent).mkdir(parents=True, exist_ok=True)
    shutil.copy2(data / lib, dest / lib)
    for path in extra:
        shutil.copy2(path, dest / lib.parent)

    dist = neuron_distribution()
    if arch == "win64":
        # delvewheel puts the DLLs nrniv.dll needs (msvcp140.dll) in
        # <dist>.libs next to the package; they go next to nrniv.dll.
        libs = neuron_package().parent / (dist.metadata["Name"].replace("-", "_") + ".libs")
        for dll in sorted(libs.glob("*.dll")):
            shutil.copy2(dll, dest / lib.parent)

    shutil.copytree(data / "share" / "nrn" / "lib", dest / "share" / "nrn" / "lib")
    copyright = next(f for f in dist.files if f.name == "Copyright")
    shutil.copy2(copyright.locate(), dest / "NEURON-Copyright")
    wheel_tags = [
        line.split(":", 1)[1].strip()
        for line in (dist.read_text("WHEEL") or "").splitlines()
        if line.startswith("Tag:")
    ]
    (dest / "SOURCE.txt").write_text(
        f"{dist.metadata['Name']} {dist.version} from PyPI ({', '.join(wheel_tags)})\n"
    )
    for path in sorted(dest.rglob("*")):
        if path.is_file() and "share" not in path.relative_to(dest).parts:
            print(path)


if __name__ == "__main__":
    if sys.argv[1:2] == ["locate"]:
        locate()
    elif sys.argv[1:2] == ["bundle"] and len(sys.argv) >= 4:
        bundle(sys.argv[2], sys.argv[3], sys.argv[4:])
    else:
        sys.exit(__doc__)
