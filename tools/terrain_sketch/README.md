# terrain_sketch

Numpy prototype of the macro terrain generator for large, procedurally generated dive sites (#952). It is the
concept art for the terrain: agree the look and the rules here on hillshade renders, then port the agreed
algorithms to GDScript under `src/site/` beside `CanyonSite`, which stays as it is.

```
uv run sketch render --seeds 3 7 11 --out <dir>   # one hillshade per seed, stations placed, log and depth histogram
uv run sketch stats --seeds 1..50                  # how many seeds pass the viability gate, and why the rest fail
uv run sketch detail --seeds 1 5 --out <dir>       # the detail pass on viable seeds: overview, crops, pad cut and fill
```

## Stages

1. **Landforms** (`landforms.py`, about 0.6 s). A map preset fixes the size (about 1.7 x 2.75 km, the golden
   ratio, 10 m macro cells) and the depth range. The base field is a warped noise field pushed into three flats
   (deep plain, mid terrace, shallow shelf) drawn from the station depth bands, with the step positions set by
   area share so every level has ground; the rises between levels wander and vary from cliff to ramp, and each
   level carries its own swales and low rises. Fault scarps, warped and broken, shift blocks up or down a level
   before the staircase. Then chasms (warped edges, swelling and pinching, one cliff wall and one ramp, uneven
   floors) with tributaries, lobed collapse pits with ledges, and elongated seamounts with summit plateaus or
   craters are pressed in with smooth min/max.
2. **Macro erosion** (`erosion.py`, about 1 s). In order: stream-power incision where there is real upstream
   drainage; talus slump (8-neighbour); transport-limited sediment routing along the flow graph (flow picks up
   material below capacity and drops it above, never on cliffs, deposits spread over neighbours); fans at
   channel mouths where a fed channel leaves steep ground (apex at the mouth, opening downslope, sized by
   drainage area, with distributary ribs); ponding, which fills closed basins (pit floors, chasm pools) part
   way with flat sediment so they become mudflats with their walls still standing; then the mudflat fill on
   gentle low ground. The mudflat weight is computed once from smoothed ground: a per-cell threshold
   recomputed each pass broke every cliff foot into teeth. Erosion also returns a sediment-thickness grid,
   drawn as a silt tint, and later the basis for choosing sediment or rock materials.
3. **Viability gate and placement** (`stations.py`, about 0.03 s). The terrain knows one kind of station: an
   id, a depth band, a footprint radius and the most relief its levelled pad can absorb. The game passes a list
   at runtime, one entry per station (`stations_example.json` is a placeholder list); what each station is,
   is not the terrain's concern. The base field's flats are derived from that list by interval stabbing: the
   fewest depths such that every station's band contains one, each flat placed in the middle of the overlap
   of the bands it serves. A map is viable when every station has ground and placement spreads the stations
   across the map with no outlier. Placement rewards spacing up to a cap and then prefers the interior, and
   keeps a 220 m margin, so stations do not all go to the edges.
4. **Detail** (`detail.py`, about 5 s, only for a map that passed the gate). Upsample to 2 m cells (about
   1.2 million), classify ground as rock (steep, little sediment) or sediment, then add detail by material:
   ridged crags, a blocky texture and warped strata ledges of varying thickness on rock; scree lumps below
   cliffs; rugosity from 70 m down to about 6 m everywhere; sand waves across a seeded current on gentle soft
   ground. A fine slump, a boulder scatter (below cliffs and on rock), then each station's pad is levelled to
   the median ground in its footprint and blended out, with the cut and fill reported per pad. The crops use a
   local-relief render (the surface smoothed over about 60 m is subtracted before shading), because plain
   hillshade at this scale shows only the big slopes.

The gate run after stage 1 agrees with the gate after stage 2 on 25 of 30 seeds (round 3), so it works as
the early filter; final placement runs again after the slow stages. 26 of 30 seeds are viable.


## Port plan: chunking (decided)

At the game's fog density (0.018 per metre) terrain is 99% hidden by about 260 m, so a camera never sees more
than about 5% of a map. Decided (Tristan, 2026-11-28): **fixed tiles with distance culling**. The 2 m grid is
cut into square tiles (for example 64 x 64 cells, 128 m), one mesh each, whose visibility range ends just past
the fog distance. The detail pass is local, so each tile's detail is generated lazily as the sub approaches,
with a small overlap so slump matches across seams; collision is per tile near the sub and the apex; the
holographic maps keep the 10 m macro grid.

Kept for reference:
- **GPU clipmap:** nested camera-centred rings with heights from a texture in the vertex shader. The upgrade
  path if clearer water extends sight lines.
- **Terrain3D addon:** clipmaps, collision, texturing and editor tools, at the cost of a native dependency
  pinned to Godot versions and its own region and material systems.

Still open: tile size, and lazy detail versus generating everything at load behind a progress screen.

## When detail runs (decided), and what a tile costs in GDScript

Decided (Tristan, 2026-11-28, #976): **background fill, nearest first.** Macro, gate and placement at load;
the per-tile detail pass then runs on worker threads from the sub's start outward; the dive starts once the
start area is ready; queries on unfinished tiles use the 10 m macro heights.

`bench/tile_bench.gd` times one 64 x 64 tile (2 m cells, 4-cell margin) in GDScript. It sits behind a
`.gdignore`; to run it, copy it into the git-ignored `.asset_work/scratch/` and run
`godot --headless --path . -s res://.asset_work/scratch/tile_bench.gd`. Results in this container (headless
editor binary, so an exported game should be no slower):

| Step | ms per tile |
| --- | --- |
| Noise, 7 layers, sampled per cell | 4.5 |
| Noise, 7 layers, filled by the engine in batches | 3.5 |
| Combine (materials, crags, strata, rugosity, ripples) | 3.1 |
| Slump, three 8-neighbour passes | 10.0 |
| Mesh build | 1.7 |
| Collision shape | 0.3 |
| **Total** | **about 19** |

The whole map is 286 tiles: about 5 s on one thread. Batched noise saves only about 1 ms and the engine's
batch output is 8-bit, so per-cell sampling (full precision) is the better choice. The slump is the costliest
step. Not yet timed: the macro stage in GDScript (flow routing and sediment routing over about 47,000 cells,
ten passes), which has the heaviest loops of the pipeline.

## The macro stage in GDScript

`bench/macro_bench.gd` times the heavy parts of the macro stage on the same 171 x 276 grid (run it the same
way as the tile benchmark). Results in the cloud container:

| Part | ms |
| --- | --- |
| Base field (7 noise fields) | 69 |
| Distance to 8 curves of 48 segments, culled to 400 m | 239 |
| Incision, 6 passes with flow routing (one routing about 67 ms) | 410 |
| Slump, 4 passes | 104 |
| Sediment routing, 10 passes with flow routing | 880 |
| Priority-flood basin fill (binary heap) | 212 |
| Gate relief windows, 4 footprint sizes | 411 |
| **Total** | **about 2.3 s** |

Flow routing sorts the grid natively by packing height and cell index into one 64-bit key, which avoids a
script comparator. Not timed: fans, ponds and the mudflat smoothing. The mudflat step repeats wide blurs
eighteen times; done naively in GDScript that would cost more than everything above, so the port uses
running-sum box blurs, which cost the same at any width. The gate windows can use the same running trick.
A rejected seed costs only the stages before the early gate.

## Caves and overhangs (exploratory, no commitment)

A heightfield holds one height per column, so it cannot hold rock above water. `caves.py` tries the usual
escape on one 160 x 160 m patch: a 3D density field (solid where positive) that starts as the heightfield,
gets 3D noise and alternating hard and soft rock beds on cliff-steep rock, has one tunnel bored into the face,
and fades to the plain heightfield at the patch's sides so the two meet exactly. About 1.7 million voxels at
2 m, built in about 3 s in numpy.

Finding: perturbing the heightfield gives notches, not overhangs. The generator's cliffs run at about 55 to 60
degrees, and nudging a sloping face does not tip it past vertical. Dramatic lips and enterable caves would
need deliberate shapes cut into the density field (a protruding slab for a lip, a capsule for a tunnel at
least 15 m across so the 10 m sub fits), or near-vertical cliffs from the macro stage.

Ways it could reach the game, roughly cheapest first:
- **Placed rock pieces:** overhang slabs, arches and cave mouths as meshes set against cliffs, the heightfield
  unchanged. Art-directable and cheap; caves stay shallow unless the piece has an interior.
- **Density patches:** at chosen cliff sites, replace a tile's heightfield with a mesh extracted from a density
  field (marching cubes), matched to the heightfield at its edges, with trimesh collision. Real overhangs and
  caves; costs a mesher in the port and a way to cut the height-map collision there.
- **Full voxel terrain:** everything as density; the largest change, and in Godot it means a native module.

## Start point, apex territory and the territory gate (Tristan, 2026-11-28, #981)

`territory.py`, run after macro erosion and before placement:

- **Start point:** a random cell among the shallowest 3% of the map (inside a 150 m margin), so a dive drops
  onto seabed quickly rather than through empty water.
- **Apex territory:** seeded at a random cell among the deepest 5%, then flooded upward: water rises from the
  seed and cells join in the order the level reaches them, connectivity respected, until the territory covers
  35% of the map. It follows depth, not distance: it fills a pit, spills over the rim and spreads along the
  deep ground. The apex's interest is meant to fade fast past its edge, a behavioural boundary, not a wall.
- **Placement aims at the territory:** the first ceil(share x N) stations that fit inside it are placed inside
  it; the rest spread anywhere.
- **Gate:** at least `min_station_share` of the stations inside the territory, and the start outside it.

The territory is computed before placement on purpose. Checked afterwards, the rules fight: placement spreads
stations across the whole map, so deep stations land in separate deep areas a single connected territory never
reaches (a deeper station list did not help: mean share 0.38).

Viable seeds of 30:

| Territory share required | Placeholder list (4 of 8 deep) | Deeper list (7 of 8 deep) |
| --- | --- | --- |
| 20% | 26 | |
| 40% | 26 | |
| 60% | 10 | 24 |
| 80% | 0 | 9 |

So difficulty is two knobs turned together: the share the gate demands, and how deep composition makes the
stations. The territory's area (35%) is a third. The start point never landed inside the territory.

## Feature attractors (Tristan, 2026-11-28, #981)

`features.py` computes distance fields over the macro grid; a station may carry attractors (in its list
entry: `"attractors": [{"feature": "vent", "max_m": 150, "weight": 1.0}]`). `max_m` is a hard limit (the
station must sit within that distance), `weight` a soft pull toward the feature. The terrain still knows
nothing about what a station is.

| Feature | Definition |
| --- | --- |
| `cliff` | Distance to the nearest cliff rim that starts less than 5 m above the cell. A rim is a cell with a drop of at least 50 m within `run_m` laterally. The height rule means the foot of a cliff ignores the cliff above it and looks for another. Computed as a banded distance transform, one per 5 m height band. |
| `vent` | Distance to the nearest sea vent. Vents (3 to 6 per map) are placed on deep ground within 120 m of a fault or chasm line, at least 220 m apart; chimneys come later from detail and decoration. |
| `cave` | No caves in the generator yet: the field is all infinite. |
| `chasm` | Distance to the nearest chasm or tributary footprint, from the generator's chasm curves. |

**Cliff definition.** Tristan's first figure, a 50 m drop within 5 m (about 84 degrees), found no cliffs: the
generator's steepest faces are less steep. Loosened (Tristan, 2026-11-28) to **30 m within 6 m** (about 79
degrees), to be tuned later in a parameter plugin. On the 2 m grid that marks about 1% of cells as rims; the
10 m grid, which placement uses, can only search one whole cell, so it marks 4 to 6%, a looser reading.

The placeholder list gives three stations an attractor (a chasm within 200 m, a cliff within 250 m, a vent
within 150 m). At a 40% territory share, 19 of 30 seeds pass with the loosened cliff rule, against 26 with no
attractors; the chasm and vent limits each reject 4 or 5 seeds, the cliff limit none. Soft weights cost no
viability.

## Port status

Stage 1 (landforms) and the early gate are ported: `src/terrain/landforms.gd` (`TerrainLandforms.build`, `terrace_bands`)
and `src/terrain/early_gate.gd` (`TerrainEarlyGate.check`), tested in `tests/unit/test_terrain_landforms.gd`. About
0.7 s per map in the cloud container. The GDScript noise is FastNoiseLite and the random draws are Godot's, so a seed
gives a different map from the prototype's, with the same character; the interval-stabbing bands match it exactly.
The early gate leaves hard attractor limits to placement, since the feature fields do not exist before erosion.

Placement (`src/terrain/placement.gd`), the late gate (`late_gate.gd`) and the entry point
`TerrainGenerator.generate(preset, stations, rules, seed)` returning a `TerrainOutput` are ported too, tested in
`tests/unit/test_terrain_placement.gd`. With the placeholder list at a 40% territory share, 15 of seeds 1..30 and 18 of
seeds 31..60 are viable (the prototype's 19 of 30); the chasm limit on station_a is the most common rejection. A full
map takes about 6.5 s in the cloud container, the feature fields (3.6 s) being the largest stage.

The detail tile stage (`src/terrain/detail_tile.gd`, rules in `detail_rules.gd`, `TerrainRules.detail`) is ported:
`TerrainDetailTile.build(output, stations, preset, rules, tx, tz, seed)` returns one 64 x 64 tile (65 x 65 vertices at
2 m) with rock weight, sediment, boulders and a report per pad touching it. Materials come from the 10 m grids
(`prepare` builds them once per map) and noise is sampled in world coordinates, so a tile does not depend on build
order and neighbours agree on a shared edge (slump is three passes, covered by the 4-cell margin). A pad's level is the
median of the unslumped ground in its footprint, sampled on its own, so every tile touching it levels to the same
height; a pad over its station's `max_relief_m` is levelled but flagged `exceeds_relief`. One tile takes about 26 ms
in the cloud container (28 ms with a pad); the macro material context about 5 ms.
