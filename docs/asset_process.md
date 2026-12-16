# Asset process: generated mechanical assets

**Alpha.** How Silent Water's mechanical and industrial assets are made: the sub's controls, displays, panels,
furniture and stations. Agents write parametric CAD scripts for the solids, Godot scenes assemble them, and the
development pipeline ([`process.md`](process.md)) builds a station from a brief and concept art, one scene per arc.

This document is the spec for asset work. The role prompts in `.github/agents/` point here; when a prompt and this
document disagree, this document wins. The evidence behind each rule is in
[`research/scene_assembly_spike.md`](research/scene_assembly_spike.md).

Organic assets (creatures, plants, corals) are built through cadkit too (the `organics` group): the M20 experiment
worked, and section 11 is their process. They go straight to a pull request like every asset (section 6.5). The image-to-3D route in
Asset Studio ([`asset_pipeline.md`](asset_pipeline.md)) remains for anything cadkit cannot reach. The hull is out of scope:
it is generated from `program.yaml` by a parametric script.

## 1. The split

- **CAD makes solids only.** A build script writes one GLB per rigid set: every static solid of a scene that shares
  one frame: one mesh with a surface per palette role ([`palette.md`](palette.md)). A moving part gets its own GLB, modelled in its own
  frame with its motion axis through the origin.
- **Godot scenes do the assembly.** Hinges, slides, springs and every other behaviour live in the scene's control
  script and node tree, never in a GLB. Scenes instance other scenes: base → control → panel → station → sub.
- **One build script per scene**, `tools/cadkit/scenes/<slug>.py`. It makes the scene's solids, checks them against
  its brief, and writes its GLBs, its `.tscn` and its catalogue entry into `assets/models/<group>/<slug>/`.
- **Generated files are never edited by hand.** A change is a change to the build script, followed by a rebuild. CI
  fails a pull request whose generated files differ from what their scripts make.
- **A solid that will be addressed on its own gets its own GLB now**, even while it is static: a lens a later
  behaviour will light, a needle, a cap. One mesh cannot have one of its parts lit or moved alone.
- **Budgeted by construction.** Triangle budgets are for performance, not a low-poly style (decision #1153): surface
  detail belongs in materials, not geometry. Round things are prisms with an explicit side count. Edges are chamfered, never
  filleted. **Solids name palette roles, never colours** (`Solid(shape, "control_interface")`): on import each surface
  gets the role's shared material, so a palette change reaches every asset with no rebuild. Pick roles by the
  palette's rules (orange for interaction, light grey for switches and selectors, red for buttons, yellow for large
  levers). `cadkit palette` lists them.

Frames (metres in Godot, millimetres in CAD): X right, Y up, Z out of the mount face.

| Group | What | Frame |
| --- | --- | --- |
| `kit` | Controls, displays and their shared parts | Back on Z=0, centred on the origin, front toward +Z |
| `panels` | A board of controls that mounts on something (a rail, a wall, a desk) | As a kit part: back on Z=0, centred |
| `furniture` | Seats and the like | On the floor at Y=0; an occupant faces -Z |
| `stations` | Floor-standing, with an operator's position | Floor at Y=0, back on Z=0, operator at +Z facing -Z |
| `organics` | Creatures and other organic forms (M20 experiment) | Centred on the origin, Y up, nose toward +Z; no mount face or floor, no mount checks |
| `equipment` | Worn gear and tools (suits, handheld equipment), in `assets/models/equipment/<slug>/` | Feet on Y=0, centred, front toward +Z; no mount face, no mount checks |
| `facility_parts` | Pieces of a facility (rooms, corridors, bulkheads) | Floor frame at Y=0, centred on X, outer face toward +Z, 0.5 m grid; no mount checks |
| `facilities` | A facility structure placed on the seabed ledge | Site frame: ground at Y=0, X along the ledge, chasm toward -Z; no mount checks |
| `vehicles` | A craft (a hull and what it carries), in `assets/models/vehicles/<slug>/` | Sub-local frame of the workhorse hull (`sub_interior/program.yaml`): X right (starboard), Y up, bow toward -Z, origin at the hull's centre; no mount checks. A `vehicles/<folder>` with no `component.yaml` (a program folder such as `sub_interior` or `scout`) is not a scene and the catalogue ignores it |

## 2. The library, and scanning it

The asset library is whatever is on the branch you are working from, and it changes with every merge. **Never work
from a remembered picture of it.** Scan it at the start of every breakdown and again at the start of every build:

```
cadkit catalogue                 # everything: generated scenes, hand-built scenes, control behaviours
cadkit catalogue toggle lamp     # entries that mention every word
cadkit catalogue --json          # the full entries
```

It reads three things, fresh each time:

- every generated scene's `component.yaml` (written by its build script);
- `tools/cadkit/catalogue/existing.yaml`: hand-built scenes the game already has (the headset, the chart screen);
- the same file's `behaviours`: the control scripts an asset may use.

A catalogue entry says what a parent needs to know without opening the scene:

| Field | Why |
| --- | --- |
| `slug`, `group`, `kind`, `summary`, `tags` | Matching. Kinds are listed below |
| `scene` | What to instance |
| `behaviour`: script, values, signal, wiring | Whether it fits a function, and how the parent connects it |
| `base`, `footprint_mm`, `stand_out_mm` | Layout and clearance checks in the parent. `footprint_mm` is [X, Y] in the mount plane: the bounding box of a rectangular part, the corner-to-corner diameter of a prism or round part (so a parent may turn it). `stand_out_mm` is the furthest point from the mount face, moving parts at their extremes included |
| `extent_radii`, `depth_mm` | For parts sized per instance: the envelope as multiples of the size |
| `mount` | The frame convention, in words |
| `set_on_instance` | Exports the parent may set: the tier-1 variations (section 4) |
| `uses` | Which scenes to recheck when a shared part changes |
| `keep_clear_mm`, `panel_cutout` | What a parent must avoid or provide |
| `triangles` | The parent's budget check |
| `built_by`, `files` | The build script, and exactly which files it generates |

| Kind | What it is |
| --- | --- |
| `solid_set` | Shared static solids with no scene; parents instance the GLBs (the control base) |
| `element` | A touched part with no base of its own; mounts on a plate or a panel (a push button) |
| `control` | A touched part on a control base (a toggle, a trackball) |
| `control_group` | Several controls reused as a unit (the map keypad) |
| `display` | Shows something and is not touched, with or without a base (a gauge, a lamp) |
| `furniture` | A seat and the like; its behaviour is bound by the parent |
| `panel` | A board of controls and displays that mounts on something |
| `station` | Floor-standing, with an operator's position |

A **behaviour** is any script a generated scene needs, for a control or a display. The catalogue's `behaviours`
list is the whole of what an asset arc may use.

## 3. When something is its own scene

Make it a scene if **any** of these hold:

1. **It moves or is touched.** It needs a control script, a pivot or a grab box.
2. **It is used twice.** A second user exists, or is in the brief being built. "Another station could plausibly use
   it" is not enough: build it as a local solid and promote it on its second use. The controls catalogue (switches,
   keys, knobs, dials, trackballs, lamps) counts as used twice by default.
3. **It is tunable content**, which the design doc wants as a Resource.
4. **It is a distinct component with a clean seam** (#2091). It's built by a different construction from its parent
   (a revolve against a loft, a duct against a hull), and it meets the parent at a simple interface: a planar face,
   a ring or a flange. Part the asset out as an engineer would, with one Part Studio per component: on the scout, the
   dome and its ring, the side thruster pods, the stern duct and prop, the roof insert, and the module interface
   plate are each a component. This holds **whether or not anything reuses it**. Each component is a full scene, with
   its own build script, `.tscn`, catalogue entry and review renders, so it can be viewed and reviewed alone. Its
   catalogue entry records its **interface frame** (for example a ring's centre and axis, or a flange face), and the
   parent places it by that frame. A piece that is a single trivial operation (a bolt, a lip, a chamfered rim) stays
   local.

Otherwise it is a **local solid** in its parent's GLB.

Refinements:

- **A reused static solid is a shared GLB, not a scene.** Parents instance the GLB directly (the control base).
- **Behaviour goes where it is decided.** A scene carries its behaviour only when it is intrinsic (a toggle is always
  a `SwitchLever`). When it depends on context (a seat is a `SonarSeat` at sonar), the scene is furniture with no
  script, and the parent binds the behaviour on a node above the instance.
- **A group of controls with no behaviour of its own is still a scene** when it is reused as a unit (the map keypad).
  It exposes its controls by node name.
- **A part needs nothing from its parent but a flat mount face.** Design it so (the trackball's ball rests on its ring
  rather than sinking into a panel hole). When that is impossible, the part declares the cutout in its entry and the
  parent's build reads it.
- **A solid that needs more than a handful of CAD operations, or blows its triangle budget, is split**, along its
  clean seams into component scenes (rule 4) rather than into more solids in the same script.

Budgets (triangles, everything a scene instances included): kit 1,500; furniture 3,000; panels 4,000; stations
12,000; organics 8,000 (the creature class); equipment 15,000 (worn gear and tools); facility_parts 2,000; facilities 60,000 (per structure scene); vehicles 20,000 (a hull, the workhorse hull's ceiling and the brief's limit, instanced scenes included). `cadkit build` fails a scene over its group's budget. A scene given a larger budget
records it as `triangle_budget` in its catalogue entry (the life_support station: 24,000; the navball: 10,000, #467), and that replaces the group's.

## 4. When a part needs to differ: three tiers

A request like "the same gauge, but its scale starts lower down" is answered at the cheapest tier that can express it.

| Tier | What changes | Where | Cost | Example |
| --- | --- | --- | --- | --- |
| 1. **Instance setting** | A detail the scene's script already exposes | An export set on the instance, in the parent's build script | None: no CAD, no rebuild of the part | A gauge's range, sweep, where its scale starts and stops, title, radius, colours |
| 2. **Build parameter** | The shape, for every user or for a named size | The part's build script; a named variant if both shapes must exist | Its own arc; every user is rechecked by the rebuild | A deeper bezel on every gauge; the control base in 1x1, 1x2, 2x2 |
| 3. **New scene** | The footprint, the mount or the behaviour | A new slug, usually sharing helpers with the old one | A new build script and entry | A square gauge; a linear bar meter |

- **If tier 1 can't express it but should, extend the script, don't fork the shape.** Adding an export is a small
  development arc. Its default must leave existing instances exactly as they were.
- **Anything that varies per instance must not be baked into shared geometry.** The gauge's tick marks depend on its
  sweep, so the script draws them; the bezel doesn't, so it is CAD.
- **A shared part keeps its mount and footprint when it is restyled.** A restyle that can't is tier 3.
- **A part that offers more than the brief asks for is reused as it is** ("no guard needed" still takes the guarded
  toggle). Say so in the breakdown. Only an explicit "without X" makes it a tier-2 variant.

## 5. The station brief

A station, a panel or any other composite asset enters the pipeline as a **concept issue whose body is a brief**, written by the
head developer with Tristan from the template `.github/ISSUE_TEMPLATE/station_brief.md`. The station's assembly arc
commits a copy as `brief.yaml` beside the scene.

- `summary`: what the station is, in the art direction's words.
- `concept.images`: each with its repo `path`, its `role` (primary or context), its `view` in words and a `camera`
  name for the review. **Concept art must be committed before the issue is labelled**: agents cannot fetch images
  attached to an issue. Committed concept art is a final production image, made on Nano Banana Pro after exploring on 2.1
  ([`asset_pipeline.md`](asset_pipeline.md), "Which image model"). `concept.doc` if there is one.
- `concept.compare_on`: what the review may judge (massing, screen size, where controls sit and in what order, seat
  position, colour blocking). Name only things the asset itself contains: the review renders the asset alone, so
  "size relative to the rail" can't be judged unless the brief asks for that piece of rail as a context solid.
  `concept.ignore`: what it must not flag (the number, type and labels of controls; screen content; lighting mood;
  people; surroundings).
- `functions`: one entry per real game function, with its control or display, what it binds to, and whether the
  function is implemented. **Authoritative.** If the concept art draws six switches and `functions` lists one, the
  station has one.
- `constraints`: `kind` (station or panel), the frame, the triangle budget, any size limit, and where the operator
  is. The operator's eye is `seated_eye_height_m` above the seat for a station with a seat, or `operator_eye_m`, the
  eye's position in the panel's own frame, for a panel. Without one of these, reach and sight lines can't be checked.
  **Sight lines are measured from the eye. Reach is measured from the shoulder, 0.25 m below the eye**, and the
  default `reach_m` is **1.1 m**, which allows for the lean or crouch a player makes for a low or far control (#553).
  A brief may set a tighter reach, with a reason.

A bind that follows the sub's pose as drawn (a render-space bind) names `SubFrame.render_transform()`, the
smoothed pose used for rendering this frame. `SubFrame.sub_transform` is the raw replicated pose and lags or leads what
the player sees on a client, so a brief never names it for something that must line up with the rendered sub.

Every `status:` and `binds:` in a brief is a claim about the game's code. The breakdown checks each against the code
and reports what is wrong.

Worked example: [`assets/models/stations/sonar_console/brief.yaml`](../assets/models/stations/sonar_console/brief.yaml).

### 5.1 The mount gap

A station that instances a kit scene sets it **off its host face by `MOUNT_GAP_MM` (2 mm)**, so the scene's back face
is never coplanar with the face it sits on (coplanar faces flicker). The station does not cut a recess and host panels
need no change. `cadkit.mount.stand_off(out_mm)` adds the gap to an anchor's offset out of the host face.

A station opts in by listing each such mount in its entry: `body["mounts"] = [mount.record(anchor, slug, offset_mm,
host_face)]`, where `offset_mm` is the anchor's offset out of the host face. `cadkit verify` (and every build) fails
the station when the instanced scene's declared `depth_mm.behind_origin` or `in_front_of_origin` (from its
`component.yaml`; the GLB is not read) puts a face **within 0.5 mm (`COPLANAR_TOL_MM`)** of the host face; the message
names the station, anchor and depths. A station with no `mounts` key has not opted in and is not checked. Stations
not yet converted (life_support, sonar_console) are exactly those; pilot_station and map_table have converted (#596); the
conversion arcs add `mounts` to each, so there is no allow-list to empty.

### 5.2 Facility geometry checks

A `facilities` build script measures what it built with `cadkit.facility_checks` (millimetres, site frame): `expect_opening` (clear width and height of a wall's opening, probed on the solid), `expect_grounded`, `expect_overhang_supported` (struts reach the ground or the cliff face), `expect_interior_inside` (a minimum wall on every side, so no coplanar faces), and the dock checks `expect_collar_clear`, `expect_dock_envelope` (the 10 x 3.8 x 3 m hull under the arm) and `expect_clear_approach` (a straight approach from the chasm). Each fails with a message naming the part. A scene in any other group that calls one fails its build.

## 6. The loop, stage by stage

The recursion is the pipeline's arc graph. The organization agent breaks the whole station down at once, every level,
and each new scene becomes an arc that is blocked by the arcs it depends on. Leaves build first; the station's
assembly arc builds last.

| Stage | Who | What happens |
| --- | --- | --- |
| Brief | Head developer with Tristan | The concept issue, labelled `concept` when final |
| Breakdown | Organization agent | Scans the library; maps every function; proposes the arcs (6.1) |
| Plan review | Plan-review agent | Checks the breakdown (6.2) and creates the arcs; stops for Tristan only on (approval) questions (6.3) |
| Build | Development agent, one run per arc | Scans again; builds, tests, renders (6.4) |
| **Look** | **Tristan** | On the arc that delivers what the concept asked for: approves the rendered look, or sends it back, before the PR (6.5) |
| Tests | CI | The cadkit tests, `tools/check.sh`. On a PR the `cadkit` job runs the fast set plus the slow tests the changed files select, in parallel (`pytest -n auto`); a change under `tools/cadkit/cadkit/` runs everything. Pushes to `dev` and a nightly run (`cadkit-nightly.yml`) run the whole suite, and a failure there opens or updates the issue "cadkit full suite failing on dev", which closes when a full run passes. The tree sync check (`cadkit verify`) is opt-in, not run in CI (decision #2126) |
| Review | Review agent | Asset checklist; compares renders with the concept where Tristan did not already approve the look (6.6); merges |
| After the merge | Tristan | Later feedback is a short follow-up concept (6.7) |

### 6.1 Breakdown (organization agent)

For each entry in `functions`, and for the station's structure, decide against a **fresh** catalogue scan:

- **reuse**: a catalogue scene fits as it is, perhaps with instance settings (tier 1);
- **variant**: a catalogue scene needs a build parameter or a named size (tier 2), which is its own arc;
- **new scene**: by the rules in section 3. Recurse: what does that scene need?
  - **Part the structure out, not just the functions.** List the asset's components as an engineer would part out a
    design (rule 4): every distinct component along a clean seam is its own scene arc, even when nothing else uses it.
  - Give each component's arc its interface frame, and block the assembly arc on all of them.
  - Components that share nothing can run in parallel.
- **new behaviour**: a script the catalogue's `behaviours` lacks, for a control or a display. This is an ordinary
  development arc (game code under `src/`), and it blocks the scene that needs it. An asset arc never adds
  behaviour. Several new behaviours for one brief may share one arc when they would be chained anyway (the same
  folder under `src/`, the same `existing.yaml`) and fit one job;
- **local solid**: everything else, built inside its parent's arc.

The proposal's comment carries, before the arcs, a `### Breakdown` table: function → part → catalogue match →
decision. Then the arcs, shaped like this:

| Arc | `Touches:` | Blocked by |
| --- | --- | --- |
| A new or changed scene | `assets/models/<group>/<slug>`, `tools/cadkit/scenes/<slug>.py`, `tests/unit/test_<...>.gd` | The arcs for the scenes and behaviours it uses |
| A new behaviour | `src/...` as for any code arc, plus `tools/cadkit/catalogue/existing.yaml` | Usually nothing |
| The assembly (station or panel) | `assets/models/<stations or panels>/<slug>`, `tools/cadkit/scenes/<slug>.py`, `tests/unit/test_<station or panel>_<slug>.gd` | Every scene arc it instances |

Before proposing, check from the entries' footprints that the parts can fit the brief's size limit at all; an
assembly that cannot fit is a wasted run.

List **files** under `tools/cadkit/` and `tests/`, never the folders, so sibling arcs can run at once. Each scene
gets its own test file (`test_kit_<slug>.gd`, `test_panel_<slug>.gd`, `test_station_<slug>.gd`), and each behaviour
its own (`test_<script>.gd`); an arc never extends a test file another arc might touch. Two arcs that
both edit `tools/cadkit/catalogue/existing.yaml` are chained. Changes to the cadkit library itself
(`tools/cadkit/cadkit/`) are their own arc, and every scene arc that needs them is blocked by it.

Nothing is settled silently. `### Open questions` has two kinds, and each item says which:

- **(approval)**: Tristan must answer in a line before the arcs are created (6.3). Raise one only when building
  without the answer would waste a run. A conflict between the concept art and `functions`;
  a `status:` the code contradicts; an input the brief lacks that a check needs (an eye position, a size). An arc
  that depends on the answer says so in its acceptance list, and the answer is written into the arc when it is
  created.
- **(decision)**: a design question that outlives this asset and needs a `Decision:` issue.

Problems found along the way that belong to other code or other scenes go under `### Discovered work`, one line
each; plan review files them as issues on approval.

Placing the finished station in the sub (`src/sub/interior.tscn`, wiring it to game systems, retiring what it
replaces) is **not** part of the breakdown. It is ordinary development work with its own concept.

### 6.2 Plan review

On top of the usual checks:

- every `functions` entry is mapped to exactly one part, and nothing is added that the brief did not ask for;
- the break-off rule (section 3) is applied: nothing that moves is a local solid, nothing used once is a scene;
- no asset arc adds or changes a control script; each new behaviour has its own arc and blocks its users;
- reuse claims are true: the named catalogue scenes exist on `dev` and their entries fit;
- dependencies follow `uses`: a scene arc is blocked by the arc of every scene it instances that does not exist yet.

### 6.3 Questions for Tristan

The breakdown is **not** gated: plan review creates a station's arcs as soon as the plan passes. Tristan's gate on
assets is the look, at the end (6.5). (Changed on 2026-11-25, #422: the look is where his input is worth most.)

The one stop: a proposal with an open question marked **(approval)**.

1. Plan review posts `## Plan review: questions for Tristan` (each question numbered, with the options and the
   organizer's recommendation), removes `plan-proposed`, applies `needs-human` and assigns Tristan. That notifies
   him (`docs/process.md`, "Notifying Tristan"). No arcs exist yet.
2. Tristan answers in a comment, removes `needs-human` and re-applies `plan-proposed`. Plan review writes his answers
   into the arcs they affect and creates them.
3. To send the plan back instead, he comments, removes `needs-human` and applies `plan-rejected`; his rejections
   don't count toward the cap of two.

### 6.4 Build (development agent)

For an arc that creates or changes a generated scene:

1. **Scan.** `cadkit catalogue`. If something the arc was to create now exists, or a closer match has landed, use it
   and say so in the plan comment.
2. **Write or change the build script.** Parameters at the top, in millimetres. Take sizes of the scenes you use
   from their entries (`entry("<slug>")`), never from memory, and list them in `USES`. Write an `expect(...)` for
   every constraint of the brief or the arc that geometry can express: fits, clearances, reach, sight lines, travel
   at both ends of a motion, nothing behind a mount face (`expect_in_front`, which counts as an `expect`). Measure
   the solids (`bbox_mm`), not just the parameters. A constraint without a check is not met.
3. **Build.** `cadkit build`. With no names it builds the whole tree, in a staging folder, and writes nothing unless
   every scene passes, so a change to a shared part is checked against all its users. `cadkit build <slug>...` is
   scoped: it builds the named scenes, every scene that uses any of them (transitively, so a changed part is still
   checked against all its users), and the dependencies of all of those, and writes only those scenes' files. The
   output's `reasons` lists each built scene as named, user or dependency. An unknown slug fails and writes nothing.
   A failure names the scene and the check. Fix the cause; never weaken a check to pass.
4. **Test in Godot.** One test file per scene. A static part or display: it loads, has the script it should (or
   none), and its meshes fit its stated footprint and stand-out. A control: its parts are wired and it works at both
   ends of its travel. A station or panel: the wiring, every function's control present, reach from the shoulder and line of sight from the eye,
   grab boxes apart, displays facing the eye, controls working in place. `tools/check.sh` must pass.
5. **Render.** `cadkit sheet <slug>` renders the scene afresh and writes `review/views.png` beside it (and, for a station, each concept
   image beside the render from its camera). Look at the result. Fix what is plainly wrong before anyone else has to.
6. **Commit** the script, the generated files, the test and the `review/` sheets, **after** Godot has imported the
   project (`tools/check.sh` and `cadkit sheet` both do): commit each new GLB's `.import` as Godot completed it and
   each new script's `.uid`, as the existing scenes have them. In the pull request body, embed the sheets by
   commit permalink (`https://github.com/tsebens/silent_water/blob/<sha>/<path>?raw=true`).

A per-surface material override made in the Import dock lives in the `.glb.import` and is kept (docs/palette.md,
"Per-asset material overrides"). Do not delete or regenerate an `.import` that has one.

Rules:

- **A missed leaf.** If the build needs a small scene the breakdown missed, the arc may add it in the same pull
  request when it is an `element` (no base, an existing behaviour) used only by this arc's scene. Say so in the plan
  comment and the Handoff. Anything larger, or anything needing a new behaviour, is discovered work: file it and
  escalate the arc.
- **Never change a shared part to suit one parent.** That is a tier-2 change with its own arc.
- **The functional spec outranks the concept art.** The concept governs arrangement, proportion and massing.
- An assembly arc (station or panel) also commits `brief.yaml` (from the concept issue) and `breakdown.md` (from the approved
  proposal) beside the scene, and writes `review/cameras.json` from its build script: one camera per concept image,
  the operator's eye under white and red light, and orthographic front and profile. A context solid the brief asks
  for (a piece of rail) is built as a local solid and named as context in the entry.

### 6.5 No look gate

Decision #1391 (Tristan, 2026-11-30): asset arcs are not held for a look approval. A lifespan review of 123 merged arcs
found the look gate was the largest single source of waiting (median 3.75 h for the 13 arcs that used it) and it never
caught anything a follow-up request could not handle easily.

An asset arc goes from build straight to a pull request, CI, review and merge, like every other arc. The development
agent still renders the review sheets (cadkit sheets; for an arc that changes the *world*, in-game sheets from
`xvfb-run -a tools/shot.sh <camera> --sheet 0,20,100 --out sheet.png`, with `--light night`, `--size WxH` and
`--renderer` also supported and the Godot log written beside the PNG as `sheet.log`), opens every one, fixes what is
plainly wrong, commits them and embeds them in the pull request body by commit permalink (for a station, the
`*_vs_concept.png` sheets first). A look that differs from the concept art, or from what the scene was before, is
described in the pull request body. A world arc that cannot render says so in the pull request with the tail of that
log pasted in; it never deletes the attempt.

**Tristan reviews assets after merge** and files follow-up concepts for anything he wants changed. A point that belongs
to another scene, the palette or game code is discovered work, never a shared part bent to suit one parent.

### 6.6 Review

For a pull request that touches generated assets, on top of the usual checks:

1. **Sync.** CI does not run `cadkit verify` (decision #2126). No generated file was edited by hand; nothing under `assets/models/` changed
   without its build script (or a script it `uses`) changing.
2. **Checks exist.** Each constraint in the arc and the brief has an `expect` in the build script or an assertion in
   the Godot test. A build script with no checks is changes requested.
3. **Scope.** No control script added or changed in an asset arc. No shared part changed for one parent. A missed
   leaf follows the rule above.
4. **Entry.** The catalogue entry is complete enough for a parent to place the scene without opening it.
5. **Look**, from the committed `review/` sheets (open the images):
   - any scene: it reads as what it is, in the art direction's terms (modern, overbuilt, not antique), under white
     and red light; nothing floats, intersects or faces the wrong way;
   - a station: compare each `*_vs_concept.png` on the brief's `compare_on` list **only**. Differences on the
     `ignore` list are not findings. Each finding names its owner.
   - the review does not request changes on taste (6.5, decision #1391). It requires the sheets to be committed and
     embedded in the pull request, and nothing plainly broken: missing geometry, wrong palette roles, z-fighting,
     clipping.

Routing a finding:

| Owner | Action |
| --- | --- |
| The scene this pull request builds | Changes requested, through the usual rework loop and its cap |
| Another generated scene, the palette, or game code | A new issue (discovered work); not a reason to block |
| The brief or the concept art itself | A comment on the concept issue for Tristan; not a reason to block |

On accepting a station's assembly arc, the review agent also comments on the concept issue with the sheets and the
routed findings, so Tristan sees the result in one place.

### 6.7 After the merge

Most look feedback is given at the gate (6.5). Feedback after the merge (something only seen in play, or on a scene
that was a leaf under a gated arc) is a short follow-up concept that names the asset ("the wheel is too small"). The
organization agent routes it to the scene that owns the problem, at the cheapest tier, and that concept's own arc is
gated at its level.

### 6.8 Who owns the look (M13.21, #2080)

The split is the same for every generated asset, and it is what lets Tristan's choices survive the pipeline.

| Owner | Owns | Never |
| --- | --- | --- |
| **Agents** | Geometry: the build scripts, and the **default role** each part is given (`Solid(back, "upholstery")`). | Change a role `.tres`, `assets/palette/lookdev/look_dev.tscn` or an Import-dock override (an `.import` that names an external material) unless the arc or issue asks for it. |
| **Tristan** | The look: the role files `assets/palette/roles/*.tres` (and the looks in `assets/palette/looks/`), the look-dev scene `res://assets/palette/lookdev/look_dev.tscn`, and Import-dock material overrides. | |

A look pass is a Backlog issue assigned to Tristan, never an arc. If an agent's PR does change a role file, the
look-dev scene or an `.import` override (the arc asked for it), the PR body says so and review calls it out
(`.github/agents/review.md`).

**Overriding one surface's material (Import dock).** Double-click the `.glb`, Advanced Import Settings, Materials, pick
the surface, **Use External**, and choose a `.tres` (another role's, or a custom material). Godot saves it in the GLB's
`.glb.import`, keyed by the surface's material name, which is its role. Tune the roles themselves, and see the result
under cabin, stealth-red and work light, in the look-dev scene; see `docs/palette.md`, "Per-asset material overrides".

- **What survives a rebuild.** `VertexColorFix` leaves any surface with an external material exactly as it is, and
  `cadkit build` never overwrites an existing `.import`, so the override stays as long as the build script keeps the
  surface's role name. Geometry changes do not matter.
- **Stale overrides.** If a build script renames or drops a role, the override is keyed to a name the GLB no longer
  has and is ignored silently by Godot. `cadkit build` and `cadkit verify` warn about it (`<file>.glb.import: external
  material override for surface '<name>', which <file>.glb no longer has`). It is a warning, never a failure, because
  the override is Tristan's. The agent who renamed the role says so in the PR so he can re-point the override.

## 7. Tooling

`tools/cadkit/` is its own `uv` project (build123d, pinned). In the pipeline, `cadkit` is on `PATH` for the roles that
need it; locally, `uv run --project tools/cadkit cadkit ...`.

| Command | What it does |
| --- | --- |
| `cadkit catalogue [words] [--json]` | The library, read fresh |
| `cadkit check [slug...]` | Build everything in staging; write nothing; non-zero if a check fails. With slugs: only the named scenes, their users and their dependencies (the closure under `USES`), each reported with its reason |
| `cadkit build [slug...]` | The same, then write the result if every scene passed (only the scoped scenes' files, when scoped) |
| `cadkit verify [slug...]` | The same, then report generated files that are stale or hand-edited, comparing GLBs and `component.yaml` within the drift tolerances of `cadkit/drift.py`, not byte for byte; mesh geometry is compared by surface within tolerance, independent of vertex order and triangulation (CI runs it through `tests/test_tree.py`) |
| `cadkit render <slug>` | PNGs of a scene from its review cameras, into `build/renders/<slug>/` (not committed) |
| `cadkit sheet <slug>` | Review sheets in `<scene>/review/` (committed) |
| `cadkit plan <program.yaml> [out_dir]` | Check a facility's floorplan program (section 10) and draw its plans; non-zero if a check fails |

A build script (`tools/cadkit/scenes/<slug>.py`) declares `SLUG`, `GROUP` (`kit`, `furniture`, `panels`, `stations`, `organics`, `equipment`, `facility_parts`, `facilities`, `vehicles`), `USES`
and `build()`. There is no list of scenes: adding a scene adds files and edits none. The helpers are in
`cadkit.solids` (shapes, `expect`, GLB export), `cadkit.tscn` (the scene writer) and `cadkit.library` (paths, entries,
the panel module). Read an existing script of the same kind before writing one:

| Kind | Example |
| --- | --- |
| Shared solids | `control_base.py`, `gauge.py` |
| Element (no base) | `push_button.py` |
| Control on a base, with a moving part | `trackball.py`, `guarded_toggle.py` |
| Control under a hinged cap or guard (its own GLB, a pivot node on the hinge, closed by default; the entry declares `stand_out_open_mm`) | `guarded_toggle.py`, `drop_weights_button.py` |
| Control group | `map_keypad.py` |
| Furniture | `operator_seat.py` |
| Station | `sonar_console.py` |

### Anatomy of a build script

```python
"""indicator_lamp: what it is, and the brief's limits in one paragraph."""
from cadkit.solids import Solid, at, box, prism, bbox_mm, expect, expect_in_front, export_solids_glb
from cadkit.library import PLATE_T_MM, base_glb, base_size_mm, entry, out_dir, quiet_noise, res, scene_path, write_entry
from cadkit.tscn import NodePath, Scene, Xform, grab_box

SLUG, GROUP = "indicator_lamp", "kit"      # SLUG is the file's name
USES: list[str] = []                       # generated scenes this one instances or reads: entry("<slug>")
BEZEL_R, BEZEL_H = 10.0, 4.0               # parameters, in millimetres

def solids() -> list[Solid]:               # shapes, then every check, before anything is written
    bezel = prism(8, BEZEL_R, BEZEL_H, chamfer_top=1.0)       # radius is to the corners
    lo, hi = bbox_mm(bezel)
    expect(hi[2] <= 10.0, f"stands {hi[2]:.1f} mm out; the brief allows 10")
    body = [Solid(bezel, "trim_black")]                        # a palette role (docs/palette.md), never a colour
    expect_in_front(body, SLUG)
    return body

def build() -> dict:
    d = out_dir(GROUP, SLUG)
    rep = export_solids_glb(solids(), d / f"{SLUG}_body.glb", "IndicatorLampBody")   # -> glb, triangles, bbox_m
    s = Scene("IndicatorLamp")             # script="res://src/..." for a behaviour; none for a static scene
    s.node("Body", instance=rep["glb"])    # a moving part: its own GLB under a pivot node at its axis
    s.write(d / f"{SLUG}.tscn")
    write_entry(GROUP, SLUG, {             # last: it lists the files this build wrote
        "kind": "element", "summary": "...", "tags": [...], "scene": res(d / f"{SLUG}.tscn"),
        "footprint_mm": [2 * BEZEL_R, 2 * BEZEL_R], "stand_out_mm": BEZEL_H,
        "mount": "back on Z=0, centred; faces +Z", "triangles": rep["triangles"]})
    return {"slug": SLUG, "triangles": rep["triangles"]}
```

For a control, add `s.set(".", noise_profile=quiet_noise(s), pivot=NodePath("Pivot"))`, the base
(`s.node("Base", instance=base_glb(1, 2))`) and `grab_box(s, ".", size_m, centre_m)`. Shapes are build123d objects:
combine with `+` and `-`, move with `at(shape, x, y, z, rx, ry, rz)`.

**Shading.** A solid is flat-shaded by default (a normal per face). `Solid(shape, role, shading="smooth")` smooths it:
triangle corners at the same position (welded after tessellation, per solid, never across solids) get the
area-weighted average normal of the incident faces within `crease_deg` of the corner's own face (default 40, set per
solid: `Solid(..., shading="smooth", crease_deg=55.0)`); faces meeting at a sharper angle keep hard normals there, so a
coarse cylinder has smooth flanks and hard rims. A smooth solid may use a coarser tessellation than the rest:
`export_solids_glb(..., smooth_tol_mm=0.5, smooth_ang=0.8)` applies only to smooth solids. Skin joints and weights stay
per vertex, and the posed render turns smooth normals with the bones. A scene with no smooth solid writes the same
bytes as before. At the default tessellation, a few corners of a curved smooth solid may lean off where the mesh has
T-junctions; a finer `smooth_tol_mm` fixes them.

**Build scripts must be deterministic across machines.** A script's control flow must not depend on a float comparison
near a threshold: no early-exit fitting loop (`while err > tol: ...`, `break` once a residual is small enough). The
residual can land either side of the threshold on different CPUs, the loop runs one more or one fewer pass, and the
GLB bytes differ, so `cadkit verify` fails on a machine other than the one that built the file. Use a fixed iteration
count, chosen large enough that the result has converged, and `expect(...)` the result afterwards. (#1381's giant kelp
was the case that taught this.)

Rendering uses Godot (`$GODOT`, else `godot`) with the Vulkan renderer, under `xvfb-run` when there is no display.
The game's tests need only Godot: the GLBs are committed.

## 8. Milestones

- Changes to this process, to cadkit or to the role prompts: **M11 · CAD asset process**.
- Stations and other content built with the process: **the milestone the brief names**, if it names one (for
  example M16 · Science station, M19 · Sound field and countermeasures). Otherwise the open content milestone,
  **M18 · Sub interior stations, continued**. M12 · Sub interior stations is **full**: GitHub caps a parent at
  100 sub-issues, so no arc may be filed under M12.
  The organization agent uses that milestone for **every** arc of a concept that carries a brief, the behaviour
  arcs included, and does not escalate for want of a milestone. The dispatcher closes a milestone once all its
  sub-issues are closed, so the content milestone may be closed between stations; plan review reopens it when it
  files the next station's arcs.
- **Before filing, plan review checks the milestone's sub-issue count.** At 100 it is full: plan review escalates
  with the arcs **not yet created**, rather than creating arcs it cannot attach.

### 8.1 Wear (spike, #1686)

Wear is where a surface would be worn through to polished metal (`docs/palette.md`, concept #1678). `cadkit/wear.py`
computes it as a weight per vertex; nothing is tagged and no GLB is regenerated yet.

- **The wear rule.** The weight is the larger of two terms. *Convex edges:* a mesh edge between two faces that meet at
  30 degrees or more, bulging outwards, weighs 1 and falls linearly to 0 at `BAND_MM` = 8 mm from it; concave edges
  weigh 0. *Wear sources:* every surface within `SOURCE_RADIUS_MM` = 60 mm of a source's bounding box weighs from 1
  (on it) down to 0 (at the radius). A face centre away from both stays under `LOW` = 0.1.
- **The `wear_source` tag.** `Solid(shape, role, wear_source=True)` marks a solid that hands touch (a handle, lever,
  switch, seat edge, hatch rim). The tag does nothing in a scene that has not opted in.
- **Opting in.** `export_solids_glb(..., wear=True)` subdivides the triangles so the band stays narrow on a large face
  (an edge longer than the band that crosses a gradient is split at its midpoint, the same on both sides of a shared
  edge) and writes the weight to `COLOR_0` alpha (white colour). Skinned scenes cannot opt in. A scene that does not opt
  in builds the same GLBs as before. No generated GLB used `COLOR_0` before this (the only GLBs that do, the rocks under
  `assets/decorations/rocks/`, are not cadkit output).
- **Path chosen: B (shader-side edge term).** Baking the edge band (path A) costs far too many triangles: with the
  band at 8 mm, a plain 100 mm box goes from 12 to about 19,500 triangles, and on ten sampled kit scenes, forced to opt
  in, the count rose from 1.1x (`indicator_lamp`, 124 to 138) to 27x to 800x (`digital_gauge` 568 to 15,264;
  `guarded_toggle` 456 to 49,776; `bat_toggle` 404 to 65,355; `gauge` 320 to 72,890; `hand_pump` 272 to 222,978),
  against a kit budget of 1,500. Even an ideal band strip (two rows of cells along every convex edge) is about 100x on
  a small box. So wear on edges is derived in the role shader from the mesh and a build script owes nothing for it
  beyond sound chamfers (no zero-width faces, no needlessly hidden edges). A scene's GLB stays as it is.
- **What a build script owes for wear.** Tag each solid that hands touch with `wear_source=True`. Nothing else: no
  weights, no extra geometry. The tag is inert until a later arc decides how source proximity is delivered; baking it
  costs about 10x to 20x triangles on a plain box (a 400 x 300 x 10 mm panel with a 20 mm handle: 12 to 210), so it
  needs its own look at coarser steps before any scene opts in.
- **Tagged scenes (#1687).** `wear_source=True` is set on the hand-touched solids of the interior controls (levers, grips,
  buttons, toggle bats and guards, rocker pads, knob heads, pump handle, trackball, keypad) and on the seat pans, armrests,
  pedals and switch panels. No scene opts in, so every GLB is the same as before.

### 8.2 Bake (M13.29, #2133)

A scene opts in with `export_solids_glb(..., bake={"target_triangles": N, "cap": M, "fillet_mm": r})` (`cap` defaults to
30000; unknown keys or non-positive values fail the build). Every solid is filleted at `r` mm (where OCCT cannot, at 90 %
of the largest radius that fits), the finely tessellated high-poly goes to the git-ignored `.asset_work/bake/<slug>/`, and
the game GLB is tessellated from the same shapes with absolute deflection to within 10 % of `N` triangles, never over `M`.
Not for skinned scenes, and not together with `wear`. See `tools/cadkit/cadkit/bake.py`.

### 8.3 Bake maps (M13.30, #2134)

For a `bake=` scene `cadkit build` then runs Blender headless (`cadkit/blender_bake.py`, script `blender_bake_bpy.py`,
generalised from the look-dev `bake_wear_maps.py --low`): it unwraps the game mesh (Smart UV Project), bakes from the
high-poly and writes beside the GLB `<stem>_normal.png` (tangent normal), `<stem>_ao.png` and `<stem>_edges.png` (convex-edge
mask: Bevel node times short-range AO), each with its `.import`, and rewrites the GLB with the UVs and tangents. Map size is
about 1024 px per metre of the longest side, a power of two from 256 to 2048. The runner is the asset pipeline's:
`ASSET_BLENDER_RUNNER` (native, docker, auto), `ASSET_BLENDER_BIN`, `ASSET_BLENDER_IMAGE`. A build of a `bake=` scene fails
if no Blender is available. Each map carries a stamp (PNG text `cadkit_bake`: the hash and bounds of the GLB it was baked onto). `cadkit verify` does not
compare map pixels (Cycles' sampling differs between machines); it fails a map that is missing, was baked for a different GLB
than the one committed, or is stale (its stamped bounds are not those of the GLB the build script makes now). The GLB's own
sync check is unchanged. A baked scene's triangle budget is its `cap`; every other scene's is its group's. The CI cadkit
job installs Blender (`setup-blender`) for the Blender-backed test.

### 8.4 The baked route: when, and three walkthroughs (M13.33, #2137)

The baked route gives an asset real edge detail (small fillets) at a modest triangle count, and worn edges from a shared
shader. The pieces: the `bake=` option and the Blender maps (8.2, 8.3), `MaterialInstance` and the looks
(`docs/palette.md`, "Looks and MaterialInstance"), and the layout rules (`assets/palette/README.md`).

**When to opt in.** For a part the player sees up close and whose edges should read: panels, hatches, hand-held
hardware. Not for skinned scenes, not together with `wear=`, and not for small kit parts where the triangle cost is not
worth it. Every other asset stays as it is and opts in on request. The first, and the worked example, is
`tools/cadkit/scenes/capsule_wall_hatch.py` (`BAKE = {"target_triangles": 10000, "cap": 30000, "fillet_mm": 3}`).

**Budgets and names.** A baked scene's triangle budget is its `cap`, not its group's. `target_triangles` is what the
tessellation aims for (within 10 %). Maps are named `<part>_{normal,ao,edges}.png` beside the part's GLB (a part is a GLB,
`<slug>_<side>_leaf.glb` gives `<slug>_<side>_leaf_normal.png`), at about 1024 px per metre of the part's longest side. The
asset's materials are `materials/<part>_<role>.tres`. High-poly meshes stay in the git-ignored `.asset_work/`.

**The edge mask on large parts.** The bake's default edge mask is a hard line about 1 cm wide, right for hand-sized
hardware. On a part a metre or more across it leaves next to no wear. Such a part asks for a wider, softer mask:
`blender_bake.bake_maps(..., extra=["--edge-radius", "0.04", "--edge-gain", "8"])`, and may close and blur the result
(`tools/cadkit/scenes/docking_collar.py`, `_soften_edges`).

**Walkthrough 1: opt an asset in.**
1. Add `bake={"target_triangles": N, "cap": M, "fillet_mm": r}` to each `export_solids_glb(...)` call of the scene (the
   scene's own `TRIANGLE_BUDGET` is the cap, as in the hatch script). Remove `wear=` if it was set.
2. Run `cadkit build` (Blender must be available: `ASSET_BLENDER_RUNNER`, 8.3). It writes the GLBs, the three maps per
   part and each map's `.import`. Commit the maps; they are generated, never edited.
3. Open the project once so Godot imports. For each surface named after a role that has a look (a file
   `assets/palette/looks/<role>.tres`, or one of the roles in `VertexColorFix.ROLE_LOOKS`: `interior_panel` takes
   `painted_steel`, `control_interface` takes `orange_paint`, `interior_dark` and `trim_black` take `dark_paint`, and
   `hull_metal` takes the sub's grey coat `coat_grey` on a part that has the packed wear map (below), `painted_steel`
   otherwise; #2405), the import creates `materials/<part>_<role>.tres` once: a `MaterialInstance` whose parent is the
   look and whose overrides are the part's three maps. Commit those files. A role with no look keeps its projected role
   material.
4. `cadkit verify` must be clean (maps present, stamped for the committed GLB, not stale), the scene's Godot test checks
   the maps exist and the surfaces use `MaterialInstance`, and the PR shows sheets and in-game shots with `show_mask` on
   and off.

**A different look for a role on one asset, from the build script.** A part may name the look a role takes on it:
`blender_bake.set_looks(glb, {"hull_metal": "coat_grey"})` writes `<part>_looks.json` beside the GLB, and the import
uses that look instead of the role's own. The coat looks (`coat_grey`, `coat_ochre`, `coat_dark`: the sub's finishes,
on `edge_wear_paint.gdshader`) read one packed map, so the script also calls `blender_bake.pack_wear_map(glb)` after
the bake; the instance then overrides `wear_map` only. The docking collar's flange is the example. `hull_metal`
needs no `set_looks`: packing the wear map is enough for it to take `coat_grey`.

**Walkthrough 2: make a new look.** (A look pass is Tristan's: `docs/asset_process.md` 6.8; do it only when asked.)
1. Duplicate the nearest look in `assets/palette/looks/` (a `ShaderMaterial` on `wear_blend.gdshader`) and name it
   after the surface (`brushed_aluminium.tres`), never after an asset.
2. Set its colours from palette swatches, its textures from `assets/palette/textures/<surface>/`, and the wear knobs
   (`edge_lo`, `edge_hi`, `edge_strength`, `base_wear`, `ao_protects`, `breakup_strength`). Tick `show_mask` to see the
   wear mask alone, then clear it.
3. To give a role this look, name the file after the role (`assets/palette/looks/<role>.tres`), or add the role to
   `VertexColorFix.ROLE_LOOKS`. Existing instances already made for that role keep their old parent: re-point their
   `parent` in the Inspector.
4. Tune it in the editor with an asset in view: every `MaterialInstance` below it updates live.

**Walkthrough 3: override one asset.**
- *A parameter on one part* (this hatch leaf's wear is stronger): open `materials/<part>_<role>.tres` in the Inspector
  and edit the parameter. It is recorded in `overrides` and shown with a revert arrow; the revert arrow, or
  `MaterialInstance.clear_override`, returns it to the look's value. The file is never overwritten by the import or a
  rebuild.
- *A different look for one surface*: set that file's `parent` to another look, or replace the surface's material in the
  Import dock (Use External), which wins over everything (6.8; `docs/palette.md`, "Per-asset material overrides").
- *After a rebuild*: the maps are regenerated, but the instance keeps pointing at the same map paths, so it stays valid.
  If a part or role is renamed, the old `.tres` is orphaned: delete it and let the import make a new one.

## 9. Known limits of the alpha

- None of this has run on a GitHub runner yet: the cadkit environment, rendering under Xvfb, and the CI sync check.
- Builds are reproducible: `tessellate()` drops any triangulation a shape carries and meshes it serially at the given
  tolerances, and no scene uses an OCCT boolean whose result varies between runs, and the float-heavy
  steps (skin weights, rest-pose coordinates, crease normals) still differ in their last bits between CPUs. So
  `cadkit verify` (and `cadkit build`, before it rewrites a file) compares generated GLBs and `component.yaml`
  within the drift tolerances in `tools/cadkit/cadkit/drift.py`, not byte for byte: node tree, names, counts, material
  roles, attribute sets, joint names and hierarchy are exact; node transforms and inverse bind matrices are within
  0.05 mm / 5e-5; in `component.yaml` strings, lists, keys and integers (`triangles`) are exact and floats are within 0.05.
  **Mesh geometry is compared by surface, within tolerance, independent of vertex order and triangulation** (#2044):
  per primitive (matched by mesh name, primitive index and palette role) the triangle count (a grace of 2 or 0.5%),
  surface area (0.2%) and bounding box (0.3 mm), then the distance from area-weighted surface samples (and vertices) of
  each triangle set to the nearest point on the other, both ways: at most 0.3 mm anywhere and 0.05 mm on average.
  Vertex attributes are compared as fields interpolated at those sample points, away from triangle edges: shading
  normals within 2 degrees, skin weights per joint *name* within 0.002, texture coordinates within 0.1% of their range,
  colour within 0.005. A failure names the mesh, the primitive and its role, and the size of the difference against the limit.
- Renders show a blank chart screen (it draws only in a running game) and no figure for scale.
- The review agent judges the look from committed sheets; it does not re-render.
- One station has been built with the process, by hand in one session. The first pipeline-built station is the test.

## 10. Facilities

A facility is a structure or a whole site: a building on a ledge, a tunnel, a docking arm. It enters the pipeline as a
concept issue from `.github/ISSUE_TEMPLATE/facility_brief.md`, and is built under the same loop as a station
(section 6) with the differences below. The design is in the design doc, "Facilities".

### 10.1 Groups, frames and budgets

| Group | What | Frame | Budget (triangles per scene) |
| --- | --- | --- | --- |
| `facility_parts` | Modular building pieces reused across facilities: wall and slab panels, buttress fins, struts, ribbon window slots, door and hatch frames, corridor and tunnel segments, the docking collar, masts, stacks, neon strips | Floor at Y=0, centred on X, outer face toward +Z, 0.5 m grid | 2,000 |
| `facilities` | An assembled structure or a whole facility | The floorplan's site frame: ground at Y=0, X along the ledge, the chasm toward -Z | 60,000 per structure scene |

Budgets are set for about 100 m of visibility: the silhouette reads from 100 m, detail matters within 30 m, and
Godot's automatic mesh LOD does the rest. A structure's exterior and interior are **separate GLBs** within its scene, so
either can be culled. The cross-section need not be truthful: players see only the inside and the outside, so the
shell may be bigger than the rooms and the space between solid. Neither group has mount checks.

### 10.2 The program is the layout

The facility's `program.yaml` is authoritative for layout, as `functions` is for a station: rooms, doors and their
kinds, tunnels, watertight zones, objective anchors and routes. The build script reads it with
`cadkit.facility.load(path)` and instances `facility_parts` per wall, slab, door and tunnel. If the concept art
disagrees with the program, the program wins.

### 10.3 Checks

`cadkit plan <program.yaml>` checks the program's numbers and writes `site.png`, one `plan_<view>.png` per view,
`report.txt` and `layout.json`, naming every failing part: door widths (suited diver 1.0 m, carry 1.2 m, hatches exempt),
carry-route corridor width 1.6 m, headroom 2.4 m, floor space per bunk, rooms inside their structures without overlap,
a door on every room, a loop on every level, watertight doors between watertight zones, a dark-start route with no
powered door, and the rescue carry route.

A constraint without a check is not met (6.4), so the build script also measures what it built with the helpers in
`cadkit.facility_checks` (5.2): `expect_opening` for the clearances of the generated openings, `expect_grounded`
and `expect_overhang_supported` for nothing floating, `expect_interior_inside` for the interior inside the exterior,
and `expect_collar_clear`, `expect_dock_envelope` and `expect_clear_approach` for the dock. These run only for
`facilities` scenes, so other builds are no slower.

### 10.4 Review under sea light

Two more opt-in camera keys exist in `tests/scene_shot.gd` (a scene whose cameras use neither renders as before): `"light": "day"`
draws the day preset (`src/world/presets/day.tres`: the sky swatch as background and ambient, its sun, no fog), for halls with skylights;
`"cut_y": <m>` clips everything above that height by moving the camera's near plane to it (use an overhead camera looking down) and turns
shadows off for that shot, for per-level plan views.

The interior-lit review would tell nothing about an exterior. `tests/scene_shot.gd` has a `"light": "sea"` camera
preset: dark teal ambient and fog with about 100 m reach (`"reach"` overrides it), a white work light from the sub's
side, and glow so the infrastructure neon shows. A scene larger than 20 m across also gets a sea-lit automatic camera.
For a `facilities` scene, `cadkit sheet` and `cadkit render` pass `--seabed` to the shot, and the shot changes three
things; stations and kit scenes render exactly as before. Every `"sea"` camera is drawn as `sea_key`: the sea preset with a
neutral key (a soft, slightly warm light straight overhead; the teal fog, ambient and work light stay), so palette roles read
near their true tone beside the concept art. Under it stands a flat seabed patch at Y = 0 in the `floor_silt` role,
the site pad (else the scene's footprint) plus 10 m. The patch is added at render time only, never to the scene or GLB, so
`cadkit verify` needs no rebuild. The plain sea view is kept as one extra camera, `sea_only` (the in-game read), copied from the
first sea camera.
A facility's `review/cameras.json` reuses its greybox cameras (`chasm_approach`, `overview`, ...), so `cadkit sheet`
writes `*_vs_concept.png` beside the concept art painted from the same camera, and adds one interior camera per level
under white and red light, as for stations.

### 10.5 The break-off rule

A building module used by one facility is a local solid in that facility's GLB. On its **second use** it becomes a
`facility_parts` scene, the same rule as the kit (section 3).

### 10.6 Exterior sites

Unmanned infrastructure (the sensor array, drone bay, air depot, junctions, deterrent pylon) is laid out as an
**exterior site**, not a rooms-and-doors floorplan. A site program has `site` (pad margin, the sub's size),
`clearances`, `elements` (boxes and cylinders with `base_y`, `height`, `role`, `tags`), `cables` (`path`, `gauge_m`,
`break_at`), `service_points` (`element`, `at`, `y`, `stand_y`, `faces`), `sub_hover` (with an optional `dock`) and
`approach` and `cameras`.

`cadkit site <program.yaml> [out_dir]` checks it and writes `report.txt`, `site_plan.png`, `site_elevation.png` and
`layout.json` (default: `renders/` beside the program); it exits non-zero on a failed check. The checks: the flat pad
it needs; each service point's working-height band, clear water in front, and that it sits on its element; each
cable's ends, length and break on its run; sensor-post spacing; the sub's keel clearance (docked: the collar is in
the arm's underside, the hatch is under it); and the approach corridor at the sub's height. `tools/facility_plan/blockout.py`
reads `layout.json` for the greybox. A site's build script reads its program with `cadkit.site.load(path)`, the way a
station's reads `cadkit.facility.load`.

**A site's cables are laid, not modelled** (#2463, #2464, #2465). No site script exports a cable. It places
`cable_gland` instances and names the cables, with the helpers in `tools/cadkit/cadkit/site_cables.py`:

- **A cable between two glands.** Two glands that are direct children of the site scene, named `Gland_<cable>_a`
  and `Gland_<cable>_b`; or `site_cables.link`, a `Cable_<cable>` node naming its two glands by path, which reaches
  a gland inside an instanced part. The access cube carries a gland on each long side (`Gland_south`,
  `Gland_north`) for whichever site stands beside it.
- **A lead off the site** (a site's line to the network). `site_cables.lead`: a `Cable_<cable>` node from a gland
  to a `Lead_<cable>` marker a few metres toward the program's next point. The cable runs to the marker and goes
  into the seabed there.
- **A deck.** `site_cables.deck`: a `Deck_<name>` node for a plinth's top, so a cable crosses the plinth on top
  and drops off its edge instead of passing through it.

On a baked structure a gland stands on a `kit.gland` socket. When the site is placed,
`SiteCables.lay_for(scene, terrain)` (`src/network/site_cables.gd`) lays each cable with the logic that lays the
network's lines: `CablePath` plans the run out of each gland's axis, `CableRun` settles it on the ground and draws
it, `CableBed` drapes it over a cable already laid. The gland's size (field, trunk, hub) is the cable's gauge.
`tests/scene_shot.gd` lays them too, so review renders show them.

## 11. Organic assets

Creatures, plants and corals in the `organics` group (Tristan, 2026-11-29). There are too many of them to wait on
(and they are not look-gated, see 6.5): **an organic asset goes from concept to pull request with no human gate.** An asset that is merged
and usable but imperfect is better than one waiting; look, rig and movement changes come afterwards as follow-up
issues.

**The steps for one asset, in order:**

1. **Concept art** is committed with the concept (simple, one or two views). It is **guidance for the build, not a
   contract**: get reasonably close.
2. **Static model.** The build script makes the mesh, to life-accurate size, with a modest triangle count (the group
   budget is a performance limit, not a style). The art style is not low-poly: organic surfaces are smooth-shaded
   with `Solid(..., shading="smooth")` (crease angle 40 degrees by default; see "Anatomy of a build script"), keeping
   hard edges where the surface folds sharper than that.
3. **Self-review.** The development agent renders the sheets, compares them with the concept art itself, and fixes what
   is plainly off: silhouette, proportions, colour blocking, parts missing or floating. It stops when it is reasonably
   close, at most three rounds, and says in the pull request what still differs.
4. **Rig**, in the build script (the cadkit skeleton API), for anything that moves or sways. Rigid assets (hard corals,
   shells, sponges that don't sway) skip only the rig, the movement behaviour and the demo (steps 4 to 6); they
   still get their decoration entry and pull request (steps 7 and 8).
5. **Movement behaviour:** procedural, driven by a tuning Resource, **reusing a shared behaviour where one fits** (the
   fish swim `SwimModifier`, and the shared pulse and sway behaviours once they exist) before writing a new one.
6. **Demo scene** beside the asset (`<slug>_rig_demo.tscn`), on the shared demo camera and stage.
7. **Decoration entry:** as section 12 requires (a prop entry, or a spawner for mobile creatures).
8. **Pull request**, reviewed and merged as usual. The review agent checks the asset rules and that nothing is plainly
   broken; it does not hold the look to the concept art.

### 11.1 Rest-pose coordinates (M28.1, #1743)

So a surface texture can stick to a creature while it moves, every GLB in the `organics` group (skinned or static) carries each vertex's
**rest-pose position in metres, in the asset's own frame**, as texture coordinates: `TEXCOORD_0` = (x, y) and `TEXCOORD_1` = (z, 0)
(both `VEC2`, float). They are fixed per vertex, so skinning does not move them. A material samples its pattern from them
(triplanar, blended by the rest-pose normal) instead of from `VERTEX`, because Godot applies the skeleton before a material's `vertex()`
runs, so object-space `VERTEX` slides with the pose.

- `export_solids_glb` writes them when the GLB sits under an `organics/` folder (`write_glb(..., rest_coords=True)`). Every other group is written
  the same as before.
- `read_glb` returns them as `rest_coords` (n, 3, metres) and `read_skinned` as `rest_coords` per surface; `check_skinned_glb`
  fails an organic whose coordinates differ from its rest positions (or are missing), and any file that has them.

**For the organizer and plan review:** prefer few arcs: the model with its self-review is one arc, and the rig, behaviour, demo and
decoration entry may share arcs where they fit one job.

## 12. Decorative assets

Any asset meant to appear in the world as decoration has, among its arcs, a **`DecorationDef`** Resource under
`assets/decorations/` (`src/terrain/decoration/decoration_def.gd`), so the terrain decorator places it. This holds on
every route (cadkit, organic, image-to-3D or otherwise generated) and for every kind of world dressing: wreckage,
debris, barrels, rocks, vents, facility clutter, plants and corals. The entry sets the biomes, the landforms and slope
limits, the depth range (for biota), density, clustering, scale range, tilt and collision.

- **Mobile creatures** get a spawner entry instead of a prop `DecorationDef`.
- **Concepts** for world-dressing assets must give the biomes and the depth range. The organization agent carries them
  into the entry, and plan review rejects a breakdown without one.
- **Non-decorative assets** (station parts, sub controls, facility modules) say so in the concept, or are plainly not
  world dressing, and get no entry.
- The entry may share an arc with the asset's model, rig or demo where they fit one job.

Origin: Tristan, 2026-11-30, because assets were merged without anything placing them in the world.
