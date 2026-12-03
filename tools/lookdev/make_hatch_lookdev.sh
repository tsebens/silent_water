#!/usr/bin/env bash
# Rebuild the capsule wall hatch look-dev set: the high-poly filleted export (cadkit), then the decimated variants and
# their baked maps (Blender, headless). Needs uv (with tools/cadkit's environment) and Blender 4.5 on PATH, or BLENDER
# set to its binary. Extra arguments go to the bake (for example --keep 0.5,0.05 --size 2048 --edge-radius 0.01).
set -euo pipefail
cd "$(dirname "$0")/../.."
BLENDER="${BLENDER:-blender}"
HI=.asset_work/lookdev/capsule_wall_hatch/hi
OUT=assets/lookdev/capsule_wall_hatch
uv run --project tools/cadkit python tools/lookdev/hipoly_hatch.py --out "$HI"
for part in leaf frame; do
  "$BLENDER" -b --factory-startup -P tools/lookdev/bake_wear_maps.py -- "$HI/capsule_wall_hatch_left_${part}_hi.glb" "$OUT" "$@"
done
echo "Done: $OUT. Open assets/lookdev/lookdev_hatch.tscn in Godot."
