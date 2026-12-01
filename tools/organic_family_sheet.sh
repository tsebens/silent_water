#!/usr/bin/env bash
# Render the organic texture family review sheets (M28.9): one PNG per family, each showing a sphere, a capsule and the
# herring, near and far, at two water depths, under the review light.
# Usage: xvfb-run -a tools/organic_family_sheet.sh [out_dir] [family ...]   (default dir: docs/shots/organic_families)
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:-docs/shots/organic_families}"
[ $# -gt 0 ] && shift
case "$out" in /*) ;; *) out="$PWD/$out" ;; esac
mkdir -p "$out"
log="$out/sheet.log"
"${GODOT:-godot}" --path . --rendering-driver vulkan res://tests/organic_family_sheet.tscn -- "$out" "$@" >"$log" 2>&1 || { tail -20 "$log" >&2; exit 1; }
grep -E "^\[sheet\]" "$log" || true
grep -E "SCRIPT ERROR|SHADER ERROR|Parse Error" "$log" | head -5 >&2 && { echo "sheet: Godot reported errors (log: $log)" >&2; exit 1; } || true
n=0
for f in "$out"/*.png; do [ -s "$f" ] && n=$((n+1)); done
echo "wrote $n sheets to $out"
rm -f "$log"
