# source bake.sh; bake <fit json> <tag> [shaped fit json]
# Generates hard_suit.kiln.js from the template and a fit, renders it with kiln, then scores it against Tripo and the art.
# Run from this folder, with kiln.mjs here (see README) and out/ holding the art masks and Tripo voxels.
ART=../../assets/models/concepts/equipment/hard_suit/concept/hard_suit_turnaround.png
PY="uv run --project ../cadkit python"
bake () {
    python3 gen_suit.py $1 $3 && node kiln.mjs render hard_suit.kiln.js --out out/hard_suit_$2.glb --views out/turn_$2.png --capture cam_turn.json --json > out/render_$2.json 2> out/render.err
    blender -b -P dump_glb.py -- "$PWD/out/hard_suit_$2.glb" "$PWD/out/kiln_parts_$2.npz" 2>&1 | grep dumped
    $PY vox_score.py out/kiln_parts_$2.npz out/sections_$2.png 2>&1 | grep -v UV_NATIVE
    python3 measure.py out/turn_$2 out/measure_$2.png
    python3 compare.py $ART out/turn_$2 out/compare_$2.png
}
