# Station generation: prior art

Research for the room-graph-first station process (#2501, spike #2502), 2026-12-16. How shipped games and published methods generate interiors and bases, and what that means for ours. Web research only; "unverified" marks a claim that was not read in a primary source.

## In one line

**No game or paper found groups rooms into several buildings by seed and then fits shells around them; the steps either side of that are well covered, and the commonest shape for the whole is hand-made pieces assembled at load, with bounded retries and a pre-built fallback.**

## What we take from it

1. **Search over slicing trees for floor plans.** Generating a slicing tree from an adjacency graph is a recognised method (sliceable floorplanning). Exact construction is an open problem, so search instead: split the room graph recursively, test the required doors as a hard gate, size by ranges, under a fixed budget, with a known-good plan to fall back on.
2. **Keep a navigable order.** Barotrauma's fully random colonies were hard to find a way around; its developers added fixed placement rules. Void Bastards kept fixed layouts partly because "they can be learned". Variation needs rules a crew can learn.
3. **Guarantee by construction or by gate, never by hope.** Most generators silently drop what does not fit. Ours must treat required rooms as a hard gate.
4. **Bounded retries, then relax, then a pre-built fallback.** Barotrauma's ladder is ours. DunGen's unbounded retry in shipped builds is the thing to avoid.
5. **State is a second pass over finished geometry**, with the links kept (which key opens which lock) so play can be checked and repaired.
6. **Measure the generator over many seeds** on metrics chosen for this game (expressive range analysis), sweeping each parameter.
7. **An offline library of proven stations is a normal, shipped answer** (Void Bastards, GTFO, Daggerfall).

## Games

### Barotrauma outposts (the nearest match)

Read from source: [`OutpostGenerator.cs`](https://github.com/FakeFishGames/Barotrauma/blob/master/Barotrauma/BarotraumaShared/SharedSource/Map/Outposts/OutpostGenerator.cs), `OutpostGenerationParams.cs`, `OutpostModuleInfo.cs`, `Level.cs` in the same tree. The content XML (vanilla values) is not public.

- **Input.** A parameter set per outpost type: total module count; per module flag a maximum count, order, probability and difficulty range; hallway length; water percentage range; NPC and event switches. It is chosen by, in order: the mission's forced parameter set, a level override, the location type, a random allowed set. A mission cannot require one module, only a whole set.
- **Pieces.** Modules are hand-made in the submarine editor, one or several rooms each, with gap positions on their sides.
- **Algorithm.** Choose module types; grow a tree from the airlock, attaching a weighted-random module with a matching gap on each free side; swap the last leaf up to 10 times when nothing attaches; resolve overlaps afterwards by sliding a module and its subtree outward, which lengthens the hallway; stretch one hand-made hallway piece across each gap; lock or remove unused doors.
- **Shape.** A tree: no loops, one structure, no separate buildings.
- **Failure.** Six full tries; the last drops duplicates and optional modules and ignores location limits; then a pre-built fallback outpost. If required modules are still missing on the last try it loads the incomplete outpost and logs an error.
- **State.** Flooding is a random percentage per room from the parameters. Abandoned outposts are a location type with its own parameters; the mission places enemies and hostages by module flag, falling back to a random room. Events target rooms by their module's flags, with only a warning when none exists.
- **Wrecks and beacon stations** are whole hand-made files with random flooding and scripted damage (cut wires, breached walls, broken devices) laid on top.
- **Lessons stated.** Random colonies were hard to navigate, so fixed rules were added: engineering left of the dock, medical right, administration on top ([colony overhaul](https://barotraumagame.com/announcements/sneak-peek-the-colony-overhaul/)). Optional modules must stay optional: requiring them was "too error-prone" (code comment).
- **Runs** at level load from a seed shared by server and clients. Modders hit "not enough suitable modules" errors ([#13547](https://github.com/FakeFishGames/Barotrauma/issues/13547)).

### Other interiors

| Game | By hand | Generated | Playability | Source |
| --- | --- | --- | --- | --- |
| **Void Bastards** | Whole ship layouts, built in number and saved as finished levels | Contents and conditions per visit (unverified from a developer source) | Fixed layouts; chosen because stitching 3D levels "is not trivial" and layouts "can be learned" | [interview](https://gameworldobserver.com/2019/08/06/void-bastards) |
| **Heat Signature** | Sector templates of 3 to 6 rooms | Hull outline first, then sectors placed inside until it is full; locks and keys as a second pass | Every room reachable; keys placed in the shallowest dead ends, level by level (2014-15 posts; shipped version unverified) | [hull](https://www.pentadact.com/2014-02-07-randomly-generating-simple-spaceships-in-heat-signature/), [sectors](https://pentadact.com/2015-11-14-teaching-heat-signatures-ship-generator-to-think-in-sectors), [locks](https://pentadact.com/2015-11-28-generating-locks-and-keys-in-heat-signatures-ships) |
| **Shadows of Doubt** | Floor outlines, zoned into addresses | Rooms in each address: a hallway first, then rooms in order of importance, each scored at every free spot | None for required rooms: what does not fit is dropped | [DevBlog 13](https://colepowered.com/?p=34642) |
| **Unexplored** | About 5,000 graph rewrite rules | The level's graph on a 5 x 5 grid of nodes (so it can always be laid out), then locks and keys, then tiles | By construction: lock-and-key cycles; key-to-lock links are kept for a runtime repair | [write-up](https://www.boristhebrave.com/2021/04/10/dungeon-generation-in-unexplored/) |
| **Dead Cells** | Level graph per biome and all room templates | Which template fills each node | Brute force: try rooms until one matches the doors | [article](https://deepnight.net/tutorial/the-level-design-of-dead-cells-a-hybrid-approach/) |
| **Enter the Gungeon** | Flow graphs (4 to 8 a floor) and about 300 rooms | Rooms into the flow; loops laid out first, then trees, joined by corridors | Up to 3 backtracks on tree layout | [write-up](https://www.boristhebrave.com/2019/07/28/dungeon-generation-in-enter-the-gungeon) |
| **DunGen** (Unity tool) | Tiles with door sockets; a flow of main path and branches | The dungeon; required tiles are injected at a depth | A failed required injection restarts the whole dungeon; a shipped build retries without limit. Overlap is by bounding box | [docs](https://dungen-docs.aegongames.com/2.18/advanced-features/injecting-tiles/), [limits](https://dungen-docs.aegongames.com/2.18/troubleshooting/limitations/) |
| **Minecraft jigsaw** | Pieces with connector blocks; pools with fallbacks | Growth from a start piece to a depth limit; fallback pools end branches | None: a connector with no fitting piece is left empty | [wiki](https://minecraft.wiki/w/Jigsaw_structure) |
| **XCOM 2** | Plots (road networks with sockets) and parcels (buildings in three sizes) | Which parcels fill which sockets | Hand-built parts; how objectives are required is unverified | [80.lv](https://80.lv/articles/environment-storytelling-in-xcom-2) |
| **Deep Rock Galactic** | Over 100 room templates with exits for tunnels | The cave at mission start, from the mission's type, length and difficulty | Each room playtested by hand; no automatic check described | [dev post](https://devtrackers.gg/deep-rock-galactic/p/8cd5ca9c-below-decks-at-ghost-ship-cave-generation-in-deep-rock-galactic) |
| **GTFO** | Large prefabs joined at gates | The layout, from a seed fixed per expedition | Designers reroll until they like it (modding wiki; no studio statement found) | [write-up](https://google0101-ryan.github.io/2024/03/16/gtfo-levelgen.html) |
| **Prey: Mooncrash** | The whole map | Enemies, items and hazards (power out, fire, no air) per reset | Fixed layout (reviews only) | [review](https://www.vice.com/en/article/prey-mooncrash-review) |

Daggerfall generated its ordinary dungeons in development and shipped them fixed ([UESP](https://en.uesp.net/wiki/Daggerfall:Dungeons)).

## Floor plans from a room list and adjacency graph

| Method | Idea | Guarantees | Weakness |
| --- | --- | --- | --- |
| **Stochastic optimisation** ([Merrell et al. 2010](https://www.cs.princeton.edu/courses/archive/spring11/cos598A/pdfs/Merrell10a.pdf)) | Requirements to a room program, then annealing over wall positions, then a 3D exterior. The one published inside-out pipeline for a whole building | None | Seconds to 7 minutes a building; stairs blocked in 1 of 20 two-storey runs |
| **Constrained growth** ([Lopes et al. 2010](https://graphics.tudelft.nl/~rafa/myPapers/bidarra.GAMEON10.pdf)) | Seed rooms on a grid in a given outline, grow as rectangles then L-shapes, fill gaps, place doors | Fills the outline | Required adjacencies not guaranteed: test and reseed |
| **Squarified treemaps** (Marson and Musse 2010) | Subdivide an outline by room areas | Exact fill, good proportions | Ignores adjacency; corridors carved afterwards |
| **Configuration spaces and annealing** ([Ma et al. 2014](https://artemis.ms.mff.cuni.cz/main/papers/Fast_Configurable_Tile_Based_Dungeon_Level_Generator.pdf); [Edgar](https://github.com/OndrejNepozitek/Edgar-DotNet)) | Room templates and a planar graph, laid out chain by chain | Every graph edge becomes a door | Sprawling, not compact; best under 20 rooms and 3 loops; times out otherwise |
| **Rectangular duals** (Kozminski and Kinnen 1985; [GPLAN](https://arxiv.org/abs/2008.01803)) | A graph that names every wall contact gives rectangles exactly, in linear time | Exact adjacency | Wants every contact named, not just doors; no corridors |
| **Chip floorplanning** ([Wong and Liu 1986](https://scispace.com/pdf/a-new-algorithm-for-floorplan-design-fr3wvcfj40.pdf); B*-trees) | Anneal over an encoding that always decodes to a valid packing; slicing trees are one such | A valid, compact packing | Adjacency is only a cost; no game use found |
| **Constraint solvers** ([ASP](https://course.ccs.neu.edu/cs5150f14/readings/smith_asp4pcg.pdf); [MIQP](https://peterwonka.net/Publications/pdfs/2018.EG.Wenming.MIQPFloorplan.pdf)) | State the rules; a solver finds a plan | Complete | Needs an external solver |
| **Learned** (House-GAN, Graph2Plan) | Trained models | None | Needs training data: ruled out |

**Slicing trees from a graph** is *sliceable floorplanning* (Yeap and Sarrafzadeh 1995, "Sliceable floorplanning by graph dualization"). The exact theory is incomplete: no fast test is known for whether a graph has a sliceable plan ([Felsner et al.](https://arxiv.org/abs/2112.03242)). A plan is sliceable exactly when it holds no pinwheel. Our case is easier than the theory's: only doors are required, and any other wall contact is free.

- **Corridors:** as rooms (Merrell, Edgar), or carved afterwards (treemaps), which wastes space.
- **Storeys:** only Merrell couples floors, through shared stair cells, and that is its main failure. Fixing the stair cell first avoids it.
- **Outline:** given (growth, treemaps) or derived from the rooms (Merrell, Edgar, packings, duals).

Survey: [Smelik et al. 2014](https://www.cs.princeton.edu/courses/archive/fall16/cos526/papers/smelik14.pdf), section 8.

## Measuring and failing

- **Expressive range analysis** ([Smith and Whitehead 2010](https://www.pcgworkshop.com/archive/smith2010analyzing.pdf)): generate many, measure each on chosen metrics, plot the spread to see variety and bias. Sweep each parameter in steps ([Cook et al. 2019, notes](https://jazztap.github.io/2019/08/03/parameter-analysis-notes.html)).
- **Input validation:** Edgar has a builder-style level description, a 10 s timeout and diagnostics naming likely causes ([FAQ](https://ondrejnepozitek.github.io/Edgar-Unity/docs/other/faq)). DunGen validates its flow before generating and reports why each retry happened.
- **Failure handling seen:** unbounded retry (DunGen), bounded retry then relaxation then a pre-built fallback (Barotrauma), silent omission (Minecraft, Shadows of Doubt), correct by construction (Unexplored, ASP).
