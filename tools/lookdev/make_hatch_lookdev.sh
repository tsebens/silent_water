#!/usr/bin/env bash
# Rebuild the capsule wall hatch look-dev model in the asset layout (assets/palette/README.md): the filleted high-poly
# (git-ignored, .asset_work/), the game model at about 20k triangles, and its baked maps in maps/. Needs uv (with
# tools/cadkit's environment) and Blender 4.5 on PATH, or BLENDER set to its binary. Extra arguments go to the bake
# (for example --edge-radius 0.012 --crease-cut 5). The materials/ folder is hand-owned and never touched.
set -euo pipefail
cd "$(dirname "$0")/../.."
BLENDER="${BLENDER:-blender}"
HI=.asset_work/lookdev/capsule_wall_hatch/hi
OUT=assets/palette/lookdev/capsule_wall_hatch
uv run --project tools/cadkit python tools/lookdev/hipoly_hatch.py --out "$HI"
uv run --project tools/cadkit python tools/lookdev/hipoly_hatch.py --target 20000 --cap 30000 --out "$OUT"
for part in leaf frame; do
  "$BLENDER" -b --factory-startup -P tools/lookdev/bake_wear_maps.py -- "$HI/capsule_wall_hatch_left_${part}_hi.glb" "$OUT" \
    --low "$OUT/capsule_wall_hatch_left_${part}.glb" "$@"
done
echo "Done: $OUT. Open assets/palette/lookdev/capsule_wall_hatch_lookdev.tscn in Godot."
