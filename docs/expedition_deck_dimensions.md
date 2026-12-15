# Expedition deck: dimensions

The grey box for the expedition ship's operational deck (concept #2467, build #2476 and #2477, this note #2478). The numbers are
`assets/models/vehicles/expedition_deck_grey_box/program.yaml`, which the build script reads and checks; if this note and the program
disagree, the program is right and this note is the bug. Metres. Frame: bow toward -Z, +X starboard, Y up; origin on the hall floor,
on the centreline, at the middle of the hall's length. #2472 decides the rest (which vehicles must fit, the final sizes).

## Hall

| | Value |
|---|---|
| Length (inside, bow wall to stern wall) | 38.0 (z -19 to 19) |
| Beam (inside, wall to wall) | 22.0 (x -11 to 11) |
| Height at the side walls | 7.0 |
| Height at the ridge (centreline) | 11.0 |
| Walls, roof panel, floor slab | 0.4, 0.3, 0.5 |

## Moon pool

| | Value |
|---|---|
| Size (across x by along z) | 11.6 by 13.6, rectangular (the iris closes it in four triangular leaves) |
| Position | 1.4 from the bow wall; z -17.6 to -4.0, centred on the centreline |
| Depth of the shaft below the deck | 6.0 |
| Least walkway round it | 1.2 |

**The heavy.** The heavy's body is 11.0 wide (wingspan) by 13.0 long, 5.7 high. The pool clears it by 0.3 on each side across
and 0.3 at each end along the hall. That is tight but it clears; the program marks the heavy `must_fit: false` so the build reports the clearance and does not fail on it. Lifted by
the gantry, the heavy's top (hung 1.0 above the closed pool) is 0.8 under the hook's lowest point (wanted: 0.5). The workhorse
and scout fit with room to spare.

## Terraces (galleries)

Each is a rectangle [x0, x1, z0, z1] with its walking surface at y. They climb toward the stern; the layout is asymmetric.

| Level | Footprint (x by z) | Size | Surface y |
|---|---|---|---|
| Deck (L0) | the hall floor | 22.0 by 38.0 | 0.0 |
| Lower, L1 (starboard) | 1.0 to 11.0, 5.0 to 19.0 | 10.0 wide by 14.0 deep | 1.2 |
| Mid, L2 (port, map table) | -11.0 to 1.0, 8.0 to 19.0 | 12.0 wide by 11.0 deep | 3.0 |
| Top, L3 (science lab, over the lower terrace) | 0.0 to 11.0, 9.0 to 19.0 (x start follows the stairs) | 11.0 by 10.0 | 4.8 (slab 0.2 thick, glass 2.4 high) |

Head clearance wherever players walk, and under the lab: 2.0. Stairs are 1.4 wide, risers no more than 0.2, treads 0.3. Railings
are 1.0 high.

## Renders for paint-over

`cameras.json` in `assets/models/vehicles/expedition_deck_grey_box/review/` is written by the build script; `cadkit sheet`
renders it. One PNG per camera sits beside it.

| Image | View |
|---|---|
| `layout_terraces.png` | The guide's cutaway (`layout_terraces.jpg`): from inside the port wall, looking starboard, bow to the left. The grey box has no sectioned wall, so the camera stands inside it. |
| `eye_level.png` | `eye_level.jpg`: a standing view (1.7 m) from the pool's port side toward the terraces. |
| `map_table_to_sub.png` | From the map table (mid terrace, eye 1.6 above it) toward the pool, where the sub hangs. The scene has no vehicle in it. |
| `plan_deck.png`, `plan_lower.png`, `plan_mid.png`, `plan_top.png` | Orthographic plan of each level. The camera sits under the roof just above the level, so everything higher is behind it and out of the picture. |

The earlier cameras (`hall_from_stern`, `eye_level_pool_edge`, `gantry_close`, `terraces_from_pool`, `map_terrace_eye`,
`lower_terrace_eye`, `top`) are in the same folder's `views.png`.
