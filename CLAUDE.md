# Silent Water

First-person co-op submarine stealth game for a crew of four (three viable). The design source of truth is `Silent Water — Design Doc.md`. Read it before any design or gameplay work.

## Work tracking policy (mandatory)

All work is tracked on the GitHub Project board **"silent_water"** (user project #1, owner `tsebens`). This applies to agents and to Tristan alike. Be diligent:

**Pipeline roles are the exception for board moves.** An agent running as a GitHub Actions role (`.github/agents/`) changes labels only and never touches the board; the dispatcher projects labels onto it (`docs/process.md`). The Status rules below are for interactive sessions and for Tristan.

- **Every unit of work has an issue** in `tsebens/silent_water` and is on the board, before work starts.
- **Milestones are parent issues** titled `M<n> · <name>`. Units of work are **sub-issues** titled `M<n>.<k> · <name>`. Break a milestone into sub-issues when it moves to Ready.
- **Status column:** Backlog → Ready → In progress → In review → Done.
  - **Ready holds arcs only.** It is the dispatcher's queue. Work that needs a person (a playtest, files only Tristan has, a decision) stays in **Backlog** with that person assigned; it never sits in Ready.
  - Move an item to **In progress** when you start it, and **In review** when its PR is open.
  - Move it to **Done** when it is merged or the decision is recorded, then close the issue.
  - A parent milestone is Done when all its sub-issues are: the dispatcher closes it (after a quiet period). Reopen it if new work is filed under it.
- **Open design decisions** get an issue titled `Decision: …`. Record the outcome in the issue and in the design doc.
- **Discovered work** (bugs, follow-ups, scope found mid-task) gets a new issue on the board, never a silent TODO.
- Reference the issue in commits and PRs (e.g. `Refs #12`, `Closes #12`).

### Board access

The `github-projects` MCP server in `.mcp.json` provides `projects_list`, `projects_get` and `projects_write`. It authenticates with the `GITHUB_MCP_PAT` environment variable. Status options are Backlog, Ready, In progress, In review and Done. Use the `{"name": "Status", "value": "<option>"}` form for `updated_field`.

**Priority** (Critical, Important, Standard, Low) is set by Tristan, or by an interactive session on his say-so; pipeline roles never set it. The dispatcher reads it to order claims (`docs/process.md`, "Priority").

Create issues and sub-issues with the GitHub MCP tools (`issue_write` with `parent_issue_number`) where the session has them. Where it doesn't (cloud sessions, where the built-in GitHub MCP server is retired), use `gh api` REST: `POST repos/tsebens/silent_water/issues` to create, then `POST repos/tsebens/silent_water/issues/<parent>/sub_issues` with the child's id (not its number). `gh` porcelain (`gh issue`, `gh pr`) uses GraphQL and fails there.

The same server carries the `labels` toolset (`list_label`, `get_label`, `label_write`) for creating and editing repository labels. The pipeline's label set is defined in `docs/process.md`; pipeline agents apply labels but never create them.

## Session names (interactive sessions)

Tristan runs several interactive sessions on this repo at once; their titles are how he tells them apart (#1810). Pipeline roles (GitHub Actions, headless) have no session title and skip this, as does any session without the session tools (`list_sessions`, `set_session_title`).

- **Pick one name and keep it.** On your first turn (or, for a session that started before this rule, on your next turn after Tristan writes), choose the name of a **Titan from Greek mythology** that no other active silent_water session is using: list Tristan's sessions (`list_sessions`, `mine: true`) and check their titles. **Active** means any session that is not archived, idle ones included. Only silent_water sessions count: titles in his other projects follow their own rules and never block a name here. The twelve elder Titans come first: Oceanus, Tethys, Hyperion, Theia, Coeus, Phoebe, Crius, Iapetus, Mnemosyne, Themis, Cronus, Rhea; if all are taken, use a younger Titan (Atlas, Prometheus, Epimetheus, Helios, Selene, Eos, Leto, Asteria, Astraeus, Pallas, Perses, Metis). Keep that name for the life of the session.
- **Re-check after naming.** Two sessions started together can pick the same name. After setting your title, list the sessions again. If another active silent_water session has the same name and was created earlier than yours, take the next free Titan.
- **Title format:** `<Name> - <work subject>`, for example `Oceanus - seabed network concepts`. The work subject is brief: aim for 6 words or fewer, never more than 10.
- **Check it on each of Tristan's messages.** When Tristan writes, the first thing to do (after reading any queued notifications) is to check whether the title's work subject still describes what you are working on. If it does not, update it (`set_session_title` on your own session) before anything else. Automated turns (PR events, scheduled check-ins, subagent reports) skip the check and change the subject only if their work changed it. The name never changes; only the subject does.

## Assets

- **Mechanical and industrial assets** (controls, displays, panels, furniture, stations) are generated: parametric CAD scripts make the solids, Godot scenes assemble them, and the pipeline builds a station from a brief and concept art. The spec is [`docs/asset_process.md`](docs/asset_process.md). Read it before touching `assets/models/kit`, `furniture`, `stations` or `tools/cadkit/`.
- **Ownership of the look** ([`docs/asset_process.md`](docs/asset_process.md), section 6.8). Agents own geometry and give each part a default role. **Tristan owns the look:** the role `.tres` files (`assets/palette/roles/`), the look-dev scene (`assets/palette/lookdev/look_dev.tscn`) and Import-dock material overrides ([`docs/palette.md`](docs/palette.md)). Agents never change those without being asked; look passes are Backlog issues assigned to Tristan.
- **Never hand-edit a generated file** (anything listed under `files` in a scene folder's `component.yaml`). Change its build script in `tools/cadkit/scenes/` and run `cadkit build`.
- **Baked wear materials** (a `bake=` scene: filleted high-poly, baked maps, shared wear shader): the route and its three walkthroughs (opt an asset in, make a look, override one asset) are in [`docs/asset_process.md`](docs/asset_process.md), 8.4; looks and `MaterialInstance` are in [`docs/palette.md`](docs/palette.md).
- **Concrete structures** (a junction's vault, the access cube's shell, a plant's hall) are modelled as kiln programs with the structure kit and baked by one command, `python3 tools/structure_kit/structure.py build <slug>`, from their entries in `tools/structure_kit/structures.yaml`. The route is in [`tools/structure_kit/README.md`](tools/structure_kit/README.md), "From program to game asset". Their outputs are generated files: change the program or the manifest and rebuild.
- **Facilities** (buildings, tunnels, docking arms) are built from a brief and a floorplan program under the same process: [`docs/asset_process.md`](docs/asset_process.md), section 10, and `cadkit plan`.
- **Scan the asset library before designing or reusing anything:** `cadkit catalogue`. It changes with every merge.
- **Organic assets** (creatures, plants, corals) are also built by cadkit: one build script per asset in `tools/cadkit/scenes/` (the `organics` group), which writes the mesh, its skeleton and skin weights. A behaviour in `src/creature/`, tuned by a Resource, drives the motion. Each asset folder has a hand-made `<asset>_rig_demo.tscn` using the shared demo camera (`src/lab/demo_camera.tscn`). It is not a generated file, so it is not listed under `files`.
- **Terrain** is generated at runtime by `src/terrain/` and tuned in the Terrain Lab editor plugin (`addons/terrain_lab/`).
- **Concept art: Nano Banana 2.1 by default, including the final images** (#1000, #2265 round 16; [`docs/asset_pipeline.md`](docs/asset_pipeline.md), "Which image model").
  - **On 2.1** (`asset concept --image-provider google`): every round, and the images locked and committed as concept art.
  - **On Pro** (`--image-provider google-pro`): only when a specific need shows that 2.1 can't meet, or when Tristan asks. A side-by-side on the control module panels (#2265, round 16) found Pro's gain marginal, and it invented details.
  - **Re-making a variant on Pro:** refine it with `--image-provider google-pro`, which re-passes the same greybox.
  - **Why:** Pro costs about four times as much per image.
- **Suits and other character-like assets from concept art** can go through the **Tripo route** (trial): Tripo makes the parts and the rig, local scripts make the low-poly, the role masks and the binding. The workflow is [`docs/tripo_route.md`](docs/tripo_route.md); the scripts are in `tools/tripo_route/`.
- The image-to-3D route in Asset Studio ([`docs/asset_pipeline.md`](docs/asset_pipeline.md)) stays for anything cadkit can't model. The sub's hull is generated from `assets/models/vehicles/sub_interior/program.yaml` by a parametric script, to palette roles and triangle budgets. Onshape remains only as the source of the legacy `assets/sub/sub_model.glb` until the hull arc (#396) replaces it.

## Tech

- **Engine:** Godot 4.7.2. The cloud environment's setup script installs it as `godot` on `PATH`. Run headless with `godot --headless`.
- **Language:** typed GDScript everywhere, with type hints on every variable, parameter and return. The one exception is tooling under `tools/` (the asset pipeline backend in `tools/asset_pipeline/` and cadkit in `tools/cadkit/`, both run with `uv`), which may be Python; game code and the Godot editor plugin stay GDScript (#220).
- **cadkit (generated assets):** `uv run --project tools/cadkit cadkit <catalogue|check|build|verify [slug...]|render|sheet>` (tests: `uv run pytest` in `tools/cadkit/`). build123d is pinned; no Blender needed. Rendering needs a display or `xvfb-run`, and a Vulkan driver.
- **Asset pipeline:** `uv run asset <command>` in `tools/asset_pipeline/` (tests: `uv run pytest`). Keys live in the git-ignored `tools/asset_pipeline/.env` (template: `.example.env` beside it); scratch meshes and rejected variants in the git-ignored `.asset_work/`.
- **Blender (asset cleanup):** 4.5 LTS, native or in Docker (`ASSET_BLENDER_RUNNER=native|docker|auto`; `uv run asset blender-image build` makes the image). Version pin in `tools/asset_pipeline/versions.yaml`.
- **Networking:** listen server, host-authoritative. ENet locally now, GodotSteam later. Create the peer in exactly one function.
- **Sub frame:** the interior is a still scene. The hull and world move outside. Sync player positions in sub-local space.

## Conventions

- Small, single-purpose scenes; signals over hard references between systems.
- Autoloads only for true globals: networking, noise and audio routing.
- No HUD unless the design calls for an in-world screen.
- Content (creatures, equipment, objectives, sites) is Godot Resources so it can be tuned without code.
- Sum noise as intensity (pressure squared), never as decibels.
- **Colours come from the palette** ([`docs/palette.md`](docs/palette.md)): assets name roles, code asks `Palette.main().color(&"<swatch>")`. No colour literals in new code.
