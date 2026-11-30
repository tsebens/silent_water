#!/usr/bin/env bash
# Print the facts that can make cadkit build different GLB bytes on one machine than another.
# Run by setup-cadkit, so every job that uses cadkit (CI's `cadkit` job, the development role) logs the same report.
set -u
echo "== cadkit environment report =="
echo "-- python"
"$GITHUB_WORKSPACE/tools/cadkit/.venv/bin/python" -c '
import sys, platform
print(sys.version.replace("\n", " "))
print(platform.platform())
from importlib.metadata import version, PackageNotFoundError
for p in ("build123d", "cadquery-ocp", "cadquery-ocp-novtk", "ocp-vscode", "numpy", "trimesh", "pygltflib", "scipy"):
    try:
        print(f"{p}=={version(p)}")
    except PackageNotFoundError:
        pass
' 2>&1
echo "-- cpu"
grep -m1 'model name' /proc/cpuinfo || true
grep -m1 '^flags' /proc/cpuinfo | tr ' ' '\n' | grep -E '^(avx|avx2|avx512[a-z]*|fma|sse4_1|sse4_2|bmi1|bmi2)$' | sort | tr '\n' ' ' || true
echo
echo "nproc=$(nproc)"
echo "-- environment variables"
env | grep -E '^(OMP_|OCCT_|MKL_|OPENBLAS_|NUMEXPR_|VECLIB_|PYTHONHASHSEED|MMGT_|CSF_)' | sort || true
echo "== end report =="
