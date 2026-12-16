# Generated stations

How a manned station (outpost, research station, hub) is made for a dive from the mission's needs and the ground at its site. Concept #2310, milestone M32 (#2315). The design is in the design doc, "Facilities"; this file is the process. It is the agreed plan; the arc table below says which parts are built.

Unmanned infrastructure keeps its static models and exterior-site programs ([`asset_process.md`](asset_process.md), 10.6).

## In one line

**Structures and room layouts are made and reviewed offline; at load the game picks them, places them on the terrain, joins them with tunnels and dresses the rooms.**

## Principles

- **A station is a compound.** Several structures (habitat, lab, maintenance with life support, reactor, dock, mast), each from its own library, joined by tunnels. Variety multiplies across the libraries, and a crew can learn to recognise a structure type.
- **Offline what is expensive or judged by eye; at load what is cheap and gives a dive its feel.** Exterior shells and room graphs are offline. Choice, placement, links, room sizes, dressing and mission state are at load.
- **Needs come before terrain.** The station's needs become site requirements that the terrain honours. The station generator must then succeed on any site that meets them. The two never iterate.
- **One-way gates.** A step may retry itself a bounded number of times. Once it passes, later steps work with its output. No step's gate runs the steps after it, and no step sends work back to the one before.
- **Terrain decides placement and choice, never shape.** Every structure is ordinary architecture on a level base. The ground decides where it goes and which type suits.
- **Play is gated on the room graph, look is gated by review.** Neither is judged at load.
- **Dressing is cosmetic.** It never moves a door, a window or collision.
- **The host generates and syncs the station program.** Peers build geometry from it.

## The four definitions

| Definition | Made | What it holds |
| --- | --- | --- |
| **Compound recipe** | At load, from the brief | Structure kinds required; which pairs must or may be linked by a tunnel; siting rules (dock at a drop, reactor set apart and preferably behind a rise); the site requirements sent to the terrain |
| **Structure definition** | Offline, one per shell | Kind; footprint; whether it stands on the ground or cantilevers over a drop (and its overhang), and its tallest stilts; site tags it suits; interior envelope (a box per level); sockets; the layout templates proven to fit |
| **Layout template** | Offline, per structure kind | Rooms by role with a size range and needs; the door graph with door kinds and watertight zones; which room meets each tunnel port; anchors for objectives and the refuge; the routes the play gates check |
| **Station program** | At load, synced from the host | Per structure: definition, layout, grid position, rotation in fixed steps, mirror; live sockets; final room sizes; tunnels (from socket, to socket, path); pad stamps; state (power, flooding, air, objective and survivor placement) |

The first three are Godot Resources. The station program holds choices and positions on the 0.5 m grid only, never computed geometry, so it is small and reads the same on every machine.

**Sockets** are openings made offline in a shell: window, door, tunnel port, dock collar, cable gland. Each is on the 0.5 m grid with a facing and a level. At load a socket is live (a module is fitted) or blanked (a plug panel). A shell is never cut at load.

**Shells and rooms are separate geometry.** Rooms are placed inside the shell's envelope. The space between rooms and shell is never seen, so it need not be truthful ([`asset_process.md`](asset_process.md), 10.1).

### Where they live

The definitions are in `src/station_gen/` (M32.1): `StationBrief`, `StationRecipeRules` with `StructureRequirement` and `LinkRequirement`, `CompoundRecipe` (built by `CompoundRecipe.build`), `StructureDef` with `StructureSocket`, `LayoutTemplate` with `RoomSpec` and `DoorSpec`, `StructureLibrary`, and `StationProgram`. Each Resource has a `problems()` check.

Content is in `assets/station_gen/`:

- `library.tres`: the structure library. Ten footprint-only shells for the research station (two or more per kind, grounded and cantilevered) and the `compact_station` fallback. Each shell lists the layout templates proven to fit it (the fit table, M32.6).
- `layouts/`: the layout templates, one file each (M32.6). One per kind, with rooms and doors taken from the design doc's research station, plus a mirrored habitat and a dock with a suit store.
- `rules/research.tres`: the research station's needs. Habitat (one per 12 crew), lab, maintenance, dock (prefers to be within 25 m of a chasm), and reactor at least 50 m from the habitat. Tunnels: habitat to lab and to maintenance, dock to maintenance (required), reactor to maintenance (optional, up to 80 m).

**How a recipe is built.** Each requirement gives slots (`habitat_1`, ...). A link rule joins every slot of its first kind to the first slot of its second; extra slots of one kind chain to the one before. The site footprint is the largest shell of each slot's kind, times the rules' spread, as a circle's area, widened until every apart rule fits, and rounded up to a whole metre. The site entry carries one attractor per feature a structure needs or prefers. A preferred feature (`feature_required` false) only pulls the site toward it, with no limit, so a station can still be placed where the terrain has none. A required feature sets a hard limit: a structure's whole footprint must lie inside the site, so its centre is at most the site radius less its largest shell's half-diagonal from the site's centre, and the attractor reaches that much past the structure's own limit, rounded down to a whole metre. The research station at a crew of ten asks for a 45 m footprint, and its dock only prefers a chasm (Tristan, #2317): stations can sit on flat ground too. The site is loose (M32.4, below): the relief limit holds only over the rules' core.

### Siting (step 4)

`StationSiter.run(recipe, library, siting_rules, terrain, site_centre, seed)` (M32.2) places each slot on the terrain's macro height and feature fields, in 2D, and returns a `StationProgram` with the rung it reached, the attempt count, a count of rejections by reason, and a note per slot. `SitingRules` (`assets/station_gen/siting.tres`) holds the search and sample steps, the gap between structures, the tries per rung, the slab and stilt rule, the drop and shelter tests, the dock's approach corridor, the scoring weights and the fallback structure.

- **Order.** Slots that need a feature first (the dock), then those linked to a placed slot, larger shells first; a slot waiting on an apart rule goes after the one it must keep away from. Retries shuffle the order.
- **Candidates.** Every shell of the slot's kind, at every turn, on a lattice inside the site. The hard checks: inside the site, clear of placed structures and the dock's approach, apart rules both ways, within reach of a needed feature, required tunnels within their length (socket to socket), and the ground (below). The best-scoring candidate wins: preferred site tags, short links, sockets facing their partners, near the centre, with a little seeded noise.
- **Ground** (Tristan, #2317). A structure's underside sits level with the highest ground under its supported part. If the largest gap between the two is at most `slab_max_gap_m` (2 m), a pad is stamped to fill it and the structure stands on a 1 m slab; past that it stands on stilts, up to the shell's `stilt_max_m`. The largest gap alone may prove too coarse; it is the first rule, to be refined. A cantilever's overhang must be over a drop. A dock's approach over a drop scores higher but is not required, so a dock may stand on the flat.
- **Site tags** are read from the ground: flat or slope by relief, edge when the ground ahead falls away, sheltered when a rise stands between it and every habitat.
- **Determinism.** One RNG seeded from the seed and the station id drives every choice, so a seed gives a byte-identical program. Only the host sites; peers receive the program.

## Steps at load

| # | Step | Gate | If it cannot pass |
| --- | --- | --- | --- |
| 1 | **Recipe.** Brief (class, crew, mission) to compound recipe and site requirements. Runs before terrain. | None: pure rules, cannot fail | |
| 2 | **Terrain** places the site: one wide, loose footprint that requires features (a drop, a rise), not flatness; only a small core at its centre must be flat enough for the fallback. | The terrain's own gates | The terrain's own retry |
| 3 | **Pick.** Structure and layout pairs from the libraries, filtered by the site's features and the mission. | A pair exists in the fit table | Next rung of the ladder |
| 4 | **Site.** Place each structure on the terrain slice, dock first, then by how much each depends on the ground. Decide slab on a pad or stilts. | Footprint supported; clearances; dock approach clear; separation rules | Other picks, then the ladder |
| 5 | **Link.** Route tunnels between sockets. | Length, slope and bend limits | Drop an optional link; re-site for a required one, within step 4's retries |
| 6 | **Rooms.** Size each room inside its range and envelope; choose live sockets. | Rooms inside the envelope without overlap; windows on live sockets | Template defaults, which the fit table proved |
| 7 | **State.** Power, flooding, air, objectives, survivors. | Objective anchors reachable | Mission rules |
| 8 | **Build.** Instance shells, stamp late pads (`StationPads`), assemble rooms from `facility_parts`, build tunnels, furnish. | None: it builds what the program says | |

Steps 3 to 7 write the station program. Step 8 runs on every peer.

### The fallback ladder

When siting fails on a site that met the requirements, the generator steps down a fixed ladder and never loops back:

0. The first try.
1. Retry with other library picks and another order.
2. Drop optional structures and links.
3. Shrink to a compact compound: the smallest shell of each kind, half the gap.
4. A single known-good small station that fits the minimum site (`compact_station`, kind `compact`).

Seed runs record how often each rung is reached; libraries and rules are tuned until the last is rare.

## Meeting the ground

- **A slab on a pad where the ground is near level, stilts where it is not** (step 4, "Ground").
- **A late local pad** is stamped under a structure on a slab: a small level patch, taken from the station program after siting, so every peer stamps the same one.
- **Cantilevered types** are picked for a drop; the overhang is part of the structure definition.

Built in M32.4 (#2319):

- **The site is loose.** A compound's site entry (`CompoundRecipe.site_entry`) sets `StationEntry.core_m` and `levels_footprint = false`. The terrain's gates and placement test the relief limit only over that core at the site's centre: 12 m over 15 m in `rules/research.tres` (`site_core_m`, `site_max_relief_m`). Everywhere else in the 45 m footprint the ground is as the terrain made it, and the detail terrain levels none of it. The core is the ground the ladder's last structure needs: `StationRecipeRules.core_problems` checks that the fallback (`compact_station`, 24 × 16 m, stilts to 12 m) fits inside it at any turn and stands on its relief, so every site the terrain gives holds a station. The relief test reads every grid node a sample inside the core can touch (`StationEntry.relief_window`). A placeholder site keeps the old behaviour: relief over the whole footprint, levelled flat.
- **Late pads.** `StationPads.stamps(program, library, siting)` turns a station program into `TerrainStamp`s (`src/terrain/terrain_stamp.gd`), which `TerrainDetailTile.prepare` takes and applies after the station pads. A structure on a slab gets a pad under its supported part plus `pad_margin_m` (1 m), cut and filled to the slab's underside. A cantilever's overhang is only cut. A structure on stilts gets a cut to `stilt_clearance_m` below its floor, so detail the siter's 10 m grid missed never pokes through. Each blends back to natural ground over `pad_blend_m` (6 m). Boulders keep off them. The stamps come from the program alone (its floors are whole centimetres), so every peer stamps the same ground. The dive does not yet build a generated station, so nothing passes stamps there until assembly at load (M32.8).

## Tunnels

Built at load from a segment kit, along a path found by a few physical rules, as a cable is laid: straights and curves no tighter than a turn radius, ramps no steeper than a crew can climb, sinking a little into soft seabed but hardly into rock, stilts where the ground falls away, and a ladder shaft (never a short one) for a rise no ramp can make. Widths and headroom follow the carry-route clearances (`cadkit plan`). A link past the length or climb limit is dropped if optional and forces a re-site if required. The reactor's tunnel is optional: without it the crew follows the power line through the water (design doc, "Shared systems").

Routing is built in M32.5 (#2320); the 3D segment pieces and the builder are M32.15 (#2457); the physical rules, curves and the swept builder are M32.18 (#2466).

- **The kit** is a Resource of sizes and limits, `TunnelKit` (`assets/station_gen/tunnel_kit.tres`, referenced by the siting rules as `tunnel_kit`):

  | Setting | Value |
  | --- | --- |
  | Width | 3.1 m over the ribs; 2.4 m clear, 2.6 m headroom |
  | Keep-out from other structures and tunnels | 1 m |
  | Straight out of a port | 2 m, the floor level for the first 1 m (the collar); 4.5 m where a shaft must stand at the port |
  | Tightest curve | 6 m radius on the centre line |
  | Steepest ramp | 0.15 |
  | Shaft | 3 to 10 m tall (no shorter: a short ladder well looks wrong), on 3 m of level straight |
  | Slab under the floor | 0.4 m |
  | Sinking | the underside up to 1.2 m below the ground in sediment (as deep as the sediment lies; the lower walls stand 1 m above the floor, so the glass stays clear) and 0.2 m in rock. A filled pad counts as soft |
  | Floor above the ground | up to 8 m, on stilts |
  | Routed length | up to 1.5 × the link's limit |

- **The router** (`TunnelRouter`, `src/station_gen/tunnel_router.gd`) runs after every slot of an attempt is placed. It finds the plan first, then the floor along it.
  - **Order.** Required links as their structures are placed (see "In siting"), the optional ones after, nearest first. A link may use any free tunnel socket pair, nearest first; a socket joins one tunnel.
  - **Plan.** Each tunnel leaves its port straight for 2 m. Between the two ports' ends a hybrid A* searches positions (kept on the 0.5 m grid) and 16 headings: from each state it steps 1 m straight or curves a sixteenth of a turn either way at the turn radius, costing metres plus 4 m per quarter turn. It tries to finish with the shortest clear Dubins path (curve, straight, curve) onto the far port. The plan is kept as a polyline whose corners are rounded at the turn radius (`TunnelPath`); a bend past 90° is split into corners of no more than 90°.
  - **What closes a position.**
    - Coming within the keep-out of another structure, a dock's approach or a tunnel already routed.
    - Touching either structure being joined. Siting keeps only 4 m between structures, so a tunnel may run along the wall of a structure it joins. Structures are tested at the exact point, not the cell.
    - Leaving the site (its radius plus 12 m).
    - Ground no floor could follow: higher than a ramp could climb from the nearer socket, or deeper than the stilts reach.
  - **A shaft at the port** (#2474). Where the ground rises too steeply out of a port for any ramp (a dock at a cliff's foot, with rock that can't be sunk into), the floor can only be settled with a shaft right at the port, and a shaft needs a straight. When the floor cannot be settled, the plan is made again with a longer straight out of a port (`TunnelKit.shaft_run_m`: the collar plus a shaft, 4.5 m): the far port, the near port, then both.
  - **Ground.** The router reads the 10 m macro height and the sediment grid, with each structure's late pad applied (`StationPads.structure_stamps`), so a tunnel meets the ground the pads leave by a structure.
  - **Floor.** Every 0.5 m along the plan the floor must stand no lower than the ground across the tunnel's width less what it may sink, and no higher than the tallest stilts. It is level through each collar and never steeper than the steepest ramp. Within those bounds it keeps to the straight grade between the two floors and bends only where the ground makes it, as a cable lies taut and touches down only where it must. Where no such floor exists, one shaft takes the rise: the shortest one that works (at least 3 m), on a straight, nearest the middle, with the floor level for half its 3 m either side. Past the tallest shaft the link fails ("too steep for a shaft").
- **On the ladder.** An attempt whose required tunnel cannot be routed fails like one whose slot cannot be placed: it counts as the rejection "tunnel not routed", and the next try or rung follows. An optional tunnel that cannot be routed is dropped and noted in `StationSiter.Result.dropped`.
- **In siting.** Before a structure is kept, each required link to a structure already placed must be climbable over the straight distance between their sockets (`TunnelKit.climbable`: a ramp alone, or a shaft of 3 to 10 m with ramps taking the rest; a rise too steep to ramp but too short for a shaft is not), and the shortest Dubins tunnel between some socket pair must clear both structures, the others placed and ground no floor could follow (`TunnelRouter.turnable`; rejection "no room for the tunnel to turn"). Those are quick filters. The candidates that pass are then tried with the router itself, best-scoring first and at most `route_checks` (8) of them: the first whose required tunnels to the structures already placed can be laid, clear of the tunnels laid before, takes the slot, and its tunnels are kept for the attempt (rejection "its tunnels would not route"; #2474). The router's final pass then lays only the optional links.
- **Apart rules look ahead** (#2474). While a slot that must keep apart from a structure is still to place (the reactor from the habitat, 50 m, on a 45 m site), the structure it avoids scores `apart_edge_weight` (0.15) per metre from the centre, so it goes out toward the edge and leaves room across the site.
- **Why a slot failed.** The siting log names the top three rejection reasons for a slot that found no spot, e.g. `could not place reactor_1 (too close to another structure 1316, outside the site 1224, apart rule 666)`.
- **In the program** (`StationProgram` version 3), a tunnel holds its plan and its floor in whole centimetres: `path_cm` (the plan's vertices: the sockets and every corner), `radius_cm` (the turn radius its corners are rounded at) and `profile_cm` (knots of distance along the centre line and floor height; the floor is straight between knots, and a shaft is two knots at one distance). `Tunnel.path()` gives the `TunnelPath` the pads, the builder and the Station Lab all read. `problems()` checks:
  - the plan starts and ends on its sockets;
  - every corner can be rounded at the radius (the legs hold the curves, none turns past 171°);
  - the profile runs forward and spans the plan;
  - no socket is joined twice.
- **Ground.** `StationPads` cuts the ground along each tunnel to its underside below the lowest floor, in squares as wide as the tunnel every half width along the centre line, so the inside of a tunnel sunk into the seabed is clear.
- **Station Lab.** It draws each tunnel's centre line as routed: dashed when optional, with a ring at a shaft. A link left unrouted is a red dashed line between its nearest sockets.
- **The pieces** (M32.15) are one cadkit scene set, `tunnel_kit` (`tools/cadkit/scenes/tunnel_kit.py`, `facility_parts`), in the look Tristan chose on 2026-12-14 (concept: `assets/models/concepts/infrastructure/tunnel_kit/`): brutalist concrete lower walls, a faceted glass upper arch in steel mullions, an amber neon line along the crown spine, steel portal ribs. The pieces are a 1 m run (the section the builder sweeps), a rib, a mid-bay steel frame, the port collar, a stilt, and a shaft's door wall, panel and slab. They are on the baked route (`asset_process.md`, 8.4): the ribs, frames, window bars and stilt columns are `infra_metal` with the `painted_steel` look, the walls, slab, collar, stilt foot and shaft `concrete` with the `concrete_cast` look (#2466; legs are metal for now).
- **The builder** (`TunnelBuilder`, `src/station_gen/tunnel_builder.gd`) lays one program tunnel out from the pieces, in world space.
  - The run piece's section is swept along the centre line into one mesh in real metres, never scaled (the concrete is textured in object space). A joint stands at every piece end, every 1 m round a curve and every knot of the floor; each joint is mitred on plan and sheared, not tilted, so walls, glass and ribs stay vertical on a ramp. The sweep bakes its own wear maps from the section's known edges, as `RockCarve` takes its from its bevel lines (M32.20, #2471): the faces along the run are laid side by side across U, each between two section edges that are arrises (convex) or creases (concave) by how its neighbours meet it, and V runs along the tunnel at the same density. The edge and AO maps vary across U only, so each is a strip the unchanged wear shaders sample at UV, as they do any baked part's maps (the maps clamp, so V past 1 reads the same row); the baked normal is flat. Concrete's edge mask is wide, steel's a line under 1 cm. Each run material is a `MaterialInstance` of the piece's with the strip's three maps, and the steel's `tile` scaled to its density.
  - **Steel paint at one size.** `wear_blend` (`painted_steel`) tiles its paint by UV, and Smart UV Project packs a whole part into 0..1, so a 4 m rib had a seventeenth of the ladder's texture density and paint seventeen times as coarse. The kit's steel instances override `tile` to give the ladder's size in metres (6 per UV at 2.5 UV/m: `tile = 15 / density`; rib 104.5, frame 59, stilt 25.1, run 111.4). The same mismatch on other large `painted_steel` parts is #2480.
  - The sweep stops at the sockets (under the collars) and either side of a shaft.
  - Ribs stand at most 2 m apart along the centre line and at a shaft's landings, none inside a collar, with a steel frame mid-bay.
  - A stilt stands under a rib wherever the ground is more than 0.3 m below the slab.
  - A shaft is a concrete well with a doorway at each floor and the ladder under the upper one.
  - `src/station_gen/tunnel_demo.tscn` shows a hand-laid route with a quarter turn, an S-bend, ramps, a shaft and stilts.

## Rooms

Assembled at load from the wall, floor and door panels in `facility_parts`, on the 0.5 m grid, so room size can vary inside the template's range. The order of rooms does not vary: it is the template's graph. Furnishing follows the terrain decorators' pattern: each room role lists what it places and how densely.

**Templates are slicing trees** (M32.6, #2321; Tristan chose this over a free graph packed offline and over authored rectangles). Each level of a template is a tree, written as text on the template (`LayoutSlice`, `src/station_gen/layout_slice.gd`): `x(a b c)` lays its parts side by side across the width, `z(a b c)` from the front (toward the drop) to the back, and a room id is a leaf. For example the habitat's ground floor is `z(x(commons galley) hall x(medical stair lobby refuge washroom))`. So every room is a rectangle, the rooms tile the level with no gaps or overlaps, and neighbours share walls.

- **Room ranges.** A room's `min_cells` and `max_cells` bound its width (x) and depth (z). A split's range is its parts' sizes summed along its axis and the overlap of their ranges across it, so whether a tree can fill an interior is interval arithmetic.
- **Other levels.** Each level has its own tree in the same envelope. A door between rooms on adjacent levels is a stair (kind `open`) or a ladder (`hatch`), and stands where the two rooms overlap in plan: a stair needs its width by 3 m, a hatch 1 m square.
- **Arranging the rooms** (`LayoutFit`, `src/station_gen/layout_fit.gd`) is a depth-first search over the trees' splits. Each split's length is shared among its parts, nearest a target first; a seed draws other targets. A room is turned away when:
  - a tunnel port or docking collar of the shell meets it and it is not a port room, or meets it within 1.8 m of a corner (the 3.1 m tunnel with a jamb each side);
  - it needs a window and does not touch the outer wall;
  - one of its doors does not fit a wall it shares with the room beyond, with 0.25 m of wall either side.
  The search tries 20,000 room placements at most. The templates so far take about 1 ms.
- **At load,** `LayoutFit.for_load` arranges the template with the station's seed. If that finds nothing, it takes the unseeded arrangement, which the fit table proved. Storing the final room sizes in the station program comes with assembly (M32.8).

## Offline work

- **Shell library** (M32.7). One kiln program per structure kind in `tools/structure_kit/shells/` (habitat, lab, maintenance, dock, reactor, compact), written with the structure kit and run over a range of numbers (width, depth, storey height, tier reach, ribs, window rows, mast). Their look is the research hub concept and the infrastructure kit's vocabulary. Each kind's variants go on a contact sheet; Tristan keeps two or three per kind ([`asset_process.md`](asset_process.md), 6.8). Rejected shells never ship.
  - **What a shell is.** A shell stops at its floor: stilts, struts and slabs depend on the site and are built at assembly (M32.8). Its footprint is centred on the origin, on the 0.5 m grid, front toward -Z. Its tunnel ports sit mid-wall, where the templates' halls and lobbies meet them.
  - **From model to definition.** A program records what the generator needs in `root.userData.station` (kind, support, footprint, levels, overhang); the kit records the sockets and the interior envelope (`kit.envelope`). `tools/structure_kit/shells.py build` builds the kept shells listed in `shells/shells.yaml` into `assets/models/facilities/station_shells/<id>/` (the GLB, and `<id>.station.json`: the definition and a stamp). `tools/station_shells.gd` makes each a `StructureDef` in `library.tres`, replacing the entry of the same id, and `tools/station_fit.gd --write` refreshes the fit table. `shells.py check` (in `tools/check.sh`, small) fails when a kept shell's program, kit or numbers changed since its build.
  - **Interior.** A shell's `StructureDef.interior` is the envelope measured from the model, in cells of the footprint frame. A footprint-only definition has none and takes the footprint less `wall_cells`. `LayoutFit` counts port positions from the interior's corner.
  - **Not yet.** The kept shells are kiln models with plain palette roles; baking them (UVs, maps, wear) is a follow-up.
- **Layout templates.** Authored, a few per structure kind. The play gates run on the graph: a door on every room, a loop on every level, watertight doors between zones, a dark-start route with no powered door, the rescue carry route (the checks of `cadkit plan`, 10.3).
  - **Where they run** (M32.6). The gates are ported to GDScript (`LayoutGates`, `src/station_gen/layout_gates.gd`) and run in `LayoutTemplate.problems()`. `cadkit plan` stays for the hand-authored research station program. The gates:
    - every door takes a suited diver (1.0 m);
    - each room has a door;
    - a level of four rooms or more has a loop;
    - a door between watertight zones (`RoomSpec.zone`), or into a sealed room, is watertight;
    - a door between levels is a stair or a hatch;
    - passages (`RoomSpec.passage`) are at least 1.6 m wide in both directions;
    - a dorm gives each bunk 5 m².
  - **Proved by composition** (Tristan's choice over checking the assembled station at siting). Each template proves its own half of the station-wide routes:
    - its port rooms join each other with no powered door;
    - every room with a mission anchor (`RoomSpec.anchors`: survivors, power restart, data coil, comms test, bilges, life support) is reached from a port with no powered door;
    - its port rooms and its refuge (the survivors anchor) join through doors a survivor can be carried through (1.2 m, no ladder).

    Tunnels have no powered doors and are wider than the carry width, so any station built from proven parts can be walked from the dock to the reactor in the dark, and survivors carried from the refuge to the sub. Nothing runs at load.
  - The headroom and room-geometry gates need a shell, so they run in the fit table.
- **Fit table.** Every structure is tested against every template of its kind; the pairs that fit ship with the libraries, so that gate never runs at load.
  - `godot --headless --path . --script tools/station_fit.gd` prints the table and fails if the library's is stale. `-- --write` saves it, and `--plans=<dir> --seeds=<n>` draws each pair's arrangements.
  - A shell fits a template when:
    - it has the template's levels;
    - it has at least 2.4 m of headroom;
    - every level's tree can fill its interior envelope (`StructureDef.interior_cells()`, the footprint less `wall_cells`);
    - `LayoutFit` finds an arrangement.
  - `test_layout_templates.gd` fails when the table is stale.
  - Of the 15 pairs so far, 14 fit. The dock with a suit store is too wide for the 6 m arm.
  - The siter takes one of a shell's fitting templates, chosen by the seed and the slot (`StationSiter.pick_layout`). It never draws from the siting stream, so the choice cannot move a structure.
  - Windows are checked against the outer wall, not against window sockets: the shells of M32.7 put their sockets where the fitting templates' rooms need them.
- **Seed runs.** The whole process is run headless over thousands of seeds; failures and ladder rungs are counted per step.

## Station Lab

An editor plugin like the Terrain Lab. It takes a seed and a brief and runs recipe, terrain and station together, because the recipe feeds the terrain. It shows the site, the structures, the tunnels and which ladder rung was used, and lays many seeds side by side. Saved terrain slices serve as fixed test sites for the siting step.

Built in M32.3 (`addons/station_lab/`, usage in its README):

- **`StationTrial`** (`src/station_gen/station_trial.gd`) runs one seed through steps 1 to 5. The station's site entry takes the place of the placeholder site with its id, or of `station_d` (the deep band the default brief uses), so the map keeps the game's number of sites. The terrain retries as a dive does (step 2's "terrain's own retry", #2435): the seed, then up to five seeds derived from it (`DiveTerrain.seed_candidates`), and the first viable map is used. Most terrain seeds are rejected on the game's own placeholder sites too (`test_terrain_viable_fraction.gd`), so a single try measured the map generator, not the station. A trial ends sited (with its rung and which terrain seed it used), terrain failed (every try rejected; where and why on the first), site not placed, or recipe invalid. `StationTrial.Tally` counts many trials: outcomes, where terrain stopped, terrain seeds tried, rungs, rejections by reason, tunnels routed and optional links dropped, and times.
- **The tab** shows up to twelve seeds in a grid, one top-down view each. Terrain is cached per seed under a key made from the site entry alone, so editing the siting rules (or pressing Re-site) re-sites every seed in under a second each, with no new terrain.
- **Headless seed runs:** `godot --headless --path . --script tools/station_runs.gd -- --seeds=1-40` prints a line per seed and the tally (`--out=` writes it to a file). Terrain takes about 6 s a try; four threads by default. `--terrain-tries=1` takes each seed's own terrain or fails, as before #2435.
- **Fixed test sites** (M32.10, #2346) are slices of real generated terrain: `TerrainSlice` (`src/station_gen/terrain_slice.gd`) holds the macro height and feature fields over a window round a sited seed's site (the footprint radius plus 60 m), with the brief, the rules and the seed. It keeps the whole map's grid size and stores only the window, so siting on a slice is byte-identical to siting on the full terrain; saving checks that, and that siting never reads outside the window. **Save slices** in the tab, or `--save-slices` on the seed runs, writes them to `tests/fixtures/station_sites/`. `tests/unit/test_station_slices.gd` sites the station on every saved slice, with no terrain generated, and checks it reaches the rung pinned when it was saved. After a deliberate change to the library or the siting rules, re-pin with `--repin-slices` and say so in the PR. A newer terrain generator does not change a saved slice; save new ones to test what it makes.

## Arcs

| Arc | What |
| --- | --- |
| M32.1 (#2316) | The four definitions and the research station recipe (built) |
| M32.2 (#2317) | Siting on generated terrain, in 2D, with the fallback ladder (built) |
| M32.3 (#2318) | Station Lab: 2D view and seed runs (built) |
| M32.4 (#2319) | Terrain interface: feature requirements and late pads (built) |
| M32.5 (#2320) | Tunnel routing, with the segment kit's sizes and limits (built) |
| M32.6 (#2321) | Layout templates as slicing trees, play gates proved by composition, the fit table (built) |
| M32.7 (#2324) | Structure shell library: shell programs, sweeps, the converter to `StructureDef` (built) |
| M32.8 (#2322) | Assembly at load |
| M32.9 (#2323) | Station program sync and mission state |
| M32.10 (#2346) | Saved terrain slices as fixed siting test sites (built) |
| M32.15 (#2457) | Tunnel segment kit: the 3D pieces and the builder (built) |
| M32.18 (#2466) | Physical tunnel routing: turn radius, slope, sinking, shafts; the swept builder (built) |
| M32.20 (#2471) | Tunnel run: UVs and wear masks from its section's edges (built) |
| M32.21 (#2474) | Siting with the physical routing: the router tries the best spots, apart rules look ahead, shafts at ports (built) |

## Order of work

The research station is first. The first buildable piece is in two dimensions only: the recipe, a handful of footprint-only structure definitions, siting on real generated terrain, and the Station Lab view of it. Shells, rooms and tunnels in 3D follow once siting holds up over many seeds.

## Not settled

- How many structures and templates each library needs before repetition stops showing.
- Rotation steps for structures, and whether a structure may be mirrored when its sockets are not symmetric.
- Multi-level structures: each level is its own tree, joined by stairs and hatches where rooms overlap in plan (M32.6). Whether a room may span two levels (a double-height hall) is open.
- How the cable network's glands and the comms mast join the compound.
- Outposts and hubs: whether they are the same process with other recipes.
