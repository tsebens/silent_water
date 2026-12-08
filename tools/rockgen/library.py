"""The committed rock library: variants per class, written as GLBs with a manifest recording how each was made.

    uv run library.py [--out ../../assets/decorations/rocks] [--manifest manifest.json]

Every file is a pure function of (class, variant, seed) and the class profile, so re-running reproduces it exactly.
"""
from __future__ import annotations

import argparse
import json
from dataclasses import asdict
from pathlib import Path

import rockgen
from profiles import PROFILES

LIBRARY_VARIANTS = 10
LIBRARY_SEED = 0
HERE = Path(__file__).resolve().parent
DEFAULT_OUT = HERE.parent.parent / "assets" / "decorations" / "rocks"
DEFAULT_MANIFEST = HERE / "manifest.json"
# vertex data on every visual mesh (never the -convcol hull); see rockgen.convexity_colors
ATTRIBUTES = {"COLOR_0": "R edge wear, G crevice depth, B per-rock random seed, A crack cell size / 32 m (visual mesh only)"}


def entries() -> list[dict]:
    out = []
    for cls, p in PROFILES.items():
        for v in range(LIBRARY_VARIANTS):
            out.append({"class": cls, "variant": v, "seed": LIBRARY_SEED, "file": f"{cls}_{v:02d}.glb",
                        "parameters": asdict(p), "attributes": ATTRIBUTES})
    return out


def build(out: Path, manifest: Path) -> None:
    items = entries()
    for e in items:
        r = rockgen.make_rock(e["class"], e["variant"], e["seed"])
        rockgen.write_glb(r, out / e["file"])
        e["triangles"] = len(r.visual.tris)
    manifest.write_text(json.dumps({"variants_per_class": LIBRARY_VARIANTS, "entries": items}, indent=1) + "\n")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", type=Path, default=DEFAULT_OUT)
    ap.add_argument("--manifest", type=Path, default=DEFAULT_MANIFEST)
    a = ap.parse_args()
    build(a.out, a.manifest)
    print(f"wrote {len(entries())} rocks to {a.out}")


if __name__ == "__main__":
    main()
