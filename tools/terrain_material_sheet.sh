#!/usr/bin/env bash
# Render the terrain material lab (src/lab/terrain_material_lab.tscn) as a contact sheet: a row per lane (mud, mud to
# sand, sand, sand and gravel, gravel, gravel and rock, rock), a column per view (diver 1.7 m, sub 5 m, sub 20 m).
# Usage: xvfb-run -a tools/terrain_material_sheet.sh [lamp|sun|side] [out.png]   (default: lamp, .asset_work/shots/terrain_material_<light>.png)
set -euo pipefail
cd "$(dirname "$0")/.."
light="${1:-lamp}"
out="${2:-.asset_work/shots/terrain_material_${light}.png}"
case "$out" in /*) ;; *) out="$PWD/$out" ;; esac
mkdir -p "$(dirname "$out")"
timeout 600 "${GODOT:-godot}" --path . --resolution 640x360 res://src/lab/terrain_material_lab.tscn -- --sheet "$out" --light "$light" 2>&1 | grep -E "^\[lab\]|ERROR" || true
test -s "$out"
