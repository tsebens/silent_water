# Cliff formation spike (#2302)

Offline prototype of the rock drape pathway: one solid slab over a cliff the terrain generator made, carved and
weathered, with the seabed cut back to its foot. Not game code; the runtime port follows once the look is approved.

    godot --headless --path . -s tools/cliff_spike/dump_terrain.gd -- <seed> <terrain.json>
    uv run --project tools/rockgen python tools/cliff_spike/cliff3.py <terrain.json> <x0> <z0> <x1> <z1> <out dir> [seed] [style]
    DECIMATE=0.22 VIEWS=wide,close blender -b -P tools/cliff_spike/render_cliff.py -- <out dir> <out prefix>

Styles: `bedded`, `massive`, `eroded`, `fluted` (`STYLES` in `cliff3.py`). The patch used so far is seed 1,
`60 -660 240 -540` (a seamount's south flank). `cliff.py` is the first, block-stacking attempt; `cliff3.py` reuses
its terrain reader. `DECIMATE` simplifies the mesh in Blender, which removes the grid's stair-stepping.
