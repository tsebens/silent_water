# Cliff formation spike (#2302)

Offline prototype of the rock drape pathway: one solid slab over a cliff the terrain generator made, carved and
weathered, with the seabed cut back to its foot. Not game code; the runtime port follows once the look is approved.

    godot --headless --path . -s tools/cliff_spike/dump_terrain.gd -- <seed> <terrain.json>
    uv run --project tools/rockgen --with contourpy python tools/cliff_spike/cliff4.py <terrain.json> <x0> <z0> <x1> <z1> <out dir> [seed] [style]
    python tools/cliff_spike/bake_cliff.py <out dir> [map size]
    VIEWS=wide,close blender -b -P tools/cliff_spike/render_cliff.py -- <out dir> <out prefix>

The steps (`cliff4.py`, the current approach):

0. **Guide.** The slab stands along the terrain's own contour through the middle of the steep band in the rectangle,
   smoothed (`guide_smooth`), so it follows a face that curves round a plateau or a mountain. Its foot and top heights
   follow the terrain along the guide; all carving happens in a flat along-by-up plane that is bent onto the guide last.
   A contour that closes gives a ring with no ends (the noise and the bend are made to meet themselves round it);
   `LEVEL=<height>` picks the contour, e.g. a mountain's rim.
1. **Carve.** The face is a tiling of convex cells; lifts, columns, beds, joints and cracks are cuts that wander and
   bend, each cell a flat facet at its own depth, chips are oblique planes. Styles: `bedded`, `massive`, `eroded`,
   `fluted`, `blend` (all four mixed by noise fields). `BEND` scales how far the cut lines curve.
2. **Mesh.** `cliff.glb`: about 8,000 to 15,000 flat-faced triangles for a 180 m face, bevels in the mesh, edge wear
   in `COLOR_0`.
3. **Bake** (`bake_cliff.py`, cadkit's `blender_bake_bpy.py` at a cliff's scale): unwraps `cliff.glb` and writes
   `cliff_ao.png`, `cliff_normal.png` and `cliff_edges.png` beside it, 4096 px by default: the same three maps as a
   baked cadkit asset (`docs/asset_process.md`, 8.3). At about 10 px per metre the maps carry what is 0.3 m and
   larger: contact shadow in joints and under overhangs, and the relief of a more detailed source (`cliff_hi.glb`,
   when there is one; today there is none, so the normal map is flat). Bevels are too fine for that density, which
   is why they stay in the mesh. About 7 minutes on 4 cores. Regenerating the cliff deletes the maps.
4. **Rockfall.** `rocks/` holds the library rocks and `rockfall.json` their placements, started above the ground. A
   rock's size is `unit * (1 + k)`, k from a negative binomial with `r` and `p = h0 / (h0 + height ** power)`, where
   height is the face above that spot; volume and reach grow with the height too (`ROCKFALL` in `cliff4.py`). The
   render script drops them with Blender's rigid bodies in layers (`LAYERS`, default 4), largest rocks first: each
   layer falls onto the earlier ones, which are frozen where they came to rest, and a layer ends early once nearly
   all of it is still. Rocks collide as simple hulls and the seabed as a coarse copy (`COARSE`), because testing
   every rock against the full seabed mesh was most of the cost. The result is kept in `rockfall_settled.json`;
   `RESETTLE=1` runs it again.
5. **Render.** With the maps present the cliff is shown with them (`UNBAKED=1` ignores them).

**Seamount flanks (first pass).** The `mount` styles set `hug`, which keeps the rock close to the mountain near its top so the slab does not stand out in front of the rim as a wide flat shelf. It also stops a block being set back far into the plateau. Behind the top's front the silt banks steeply back up to the ground as it was, so the rim has no cut edge. `VIEWS=rim1,rim2,rim3,rim4` look down on a ring's rim a quarter at a time; `DEBUG=1` lists any place where the seabed is cut deep behind the rim. `SCALE=4` builds the formation at a quarter size and writes it out four times larger,
so the same cuts give 30 to 80 m masses on a 300 m flank; the styles `mount` (the blend, lying back in tiers) and
`columnar` (basalt flows of upright columns with rubble bands between) are made for it. Render with
`CRACK=0.03 VIEW_SCALE=6 VIEWS=front,high`. Stretch used: seed 1, `-420 -1240 120 -760` (610 m of the larger seamount's
north-west flank). The whole ring: `LEVEL=-40 SCALE=4`, rectangle `-440 -1420 680 -460`, `VIEW_SCALE=12 VIEWS=high,high2,low2`.

The patch used so far is seed 1, `60 -660 240 -540` (a seamount's south flank). Earlier attempts stay for reference:
`cliff.py` (stacked blocks; still supplies the terrain reader) and `cliff3.py` (a height-field slab; `DECIMATE`
simplifies it in the render script).

## Chasms (both walls, spurs, the rim)

- `LINES=n` dresses the `n` longest contour lines at `LEVEL` (both walls of a chasm), each its own formation;
  `ONLY=k` builds just one. Each point of seabed takes the cut of the wall it is nearest to.
- Blocks that run back through a thin spur, or round a sharp nose, are trimmed at the face of the opposing stretch
  of the same wall, so the nose comes out as a rock prow.
- `RIM=<share>` caps the rim with very large horizontal slabs (their size that share of the wall height, 0.5 say):
  the same jointing, cracks, bevels and chipped corners as the face, laid flat on bedding planes. The silt is
  cleared down to the tops of the slabs near the rim; further back they sink under it. No slab is laid where it would be squeezed or sheared behind a bend
  of the wall, reach past where the ground falls away on a ridge, or sit in a pit. `BANK=<slope>` sets how steeply
  the silt climbs behind the rim (0.8 with a cap).
- A wall is not built where the ground behind cannot hold it up (the ramp at the head of a side pocket): the rock
  fades out there as at an open end. Faces are cut into narrow strips round a tight bend so they follow it, and the
  silt behind a block's own top edge comes up to that block. `BANK_REACH` and `RIM_CLEAR` limit how far the silt is
  dug back behind the rim; `PROBE=x0,z0,x1,z1` prints each stage of the seabed along a line.
- After everything else a cleanup removes any block that neither reaches the seabed nor touches one that does
  (pieces a trim or a limit cut loose). `KEEP_LOOSE=1` skips it.
- `CAM=x,y,z,tx,ty,tz` (world metres, y up) in `render_cliff.py` adds a view from anywhere.
- `DUMP=<prefix>` writes the along-wall profiles, the seabed cut and the rock mesh, for checking.
