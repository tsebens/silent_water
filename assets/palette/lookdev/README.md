# Look-dev diorama

`lookdev.tscn` is a scene for tuning the game's look in the **Godot editor viewport**. It renders with the game's own
materials, shaders and `WorldEnvironment` settings (tonemap, glow, fog), so a change you make here is a change in the
game. No custom editor tooling.

## Opening it

Open `res://assets/palette/lookdev/lookdev.tscn` in the editor (FileSystem dock, double-click). Do not run it as the game.

## What is in it

- **Bench** (`Bench`): a mid-grey ball and a chrome ball (light direction, intensity, reflections), a colour checker
  of flat tiles (`Tiles`, one per palette swatch, paint and light, named `Tile_<swatch>`) and three plinths for
  single assets.
- **Vignette** (`Vignette`): a stand-in terrain patch (sand flat, slope, rock ledge, rocks), a facility-kit
  piece (`Station`), a sub (`Sub`, a primitive stand-in) and clusters of built decorations: corals, kelp, seaweed,
  sponges, fish and a jelly.
- **Environment**: copies `game.tscn`'s `Environment`. `volumetric_fog_enabled` is **off**, left in place to turn on
  later. If `game.tscn`'s environment changes, change it here too (`tests/unit/test_lookdev_scene.gd` fails if they
  differ).

Depth absorption and ambient come from global shader parameters; see "Depth and day/night" below.

## Depth and day/night

Select the `Depth` node (`src/lab/lookdev_depth.gd`, a `@tool` script) and use its inspector:

- **Depth M** (0 to 250 m): how far below the waterline the diorama sits. The scene's depth is the diorama's own y
  offset, the convention the world shader reads (`y_world = dot(row.xyz, p) + row.w`, with the identity row): the
  node moves the root to y = -depth, so a surface's depth is minus its y. Do not move the root by hand; the slider
  owns it.
- **Preset** (Day or Night): the `LightPreset` for ambient, scatter base and the `Key` light's colour, energy and
  direction. It calls `SurfaceLighting`'s own functions, so the editor viewport matches the game at that depth.

Changes show live in the viewport. Set the depth back to 0 before saving if you want the scene saved at the surface.

## Animation in place

Rigged assets move in the editor viewport with no travel. A `LookdevPreview` node (`src/lab/lookdev_preview.gd`, a `@tool`
script, `Vignette/Preview*`) points at an instanced asset (`target`) and a tuning Resource (`tuning`); the tuning's
type picks the behaviour, which it makes and ticks every frame, posing bones only:

| Previewed | Node | Behaviour |
|---|---|---|
| Clownfish, angelfish, herring (`Fish1` to `Fish3`) | `PreviewFish1` to `3` | `SwimModifier`: swim on the spot |
| Moon jelly (`Jelly`) | `PreviewJelly` | `PulseModifier`: pulse in place |
| Giant kelp (`Kelp`), seaweed (`Seaweed`) | `PreviewKelp`, `PreviewSeaweed` | `SeaweedSway`: sway |

Inspector knobs: `intensity` (swim speed or pulse strength), `current` and `current_direction` (sway), `running`
(untick to freeze a pose). To animate another rigged asset, add a `LookdevPreview` node, set `target` and drop its
tuning Resource in `tuning`. After changing `tuning` or `target` in the inspector, reload the scene to rebuild.

The behaviours are made by the preview and never saved into the scene, and the skeleton returns to rest when the
node leaves the tree. To make them run in the editor, `SwimModifier`, `PulseModifier`, `SeaweedSway`, `SwimWave` and
their tuning scripts in `src/creature/` carry `@tool`; game behaviour is unchanged.

**Left static:** corals (`Staghorn`, `PillarCoral`, `TableCoral`) and sponges (`Sponge`, `BarrelSponge`) have no
behaviour to preview (no sway or pulse script is attached to them). The sea anemone swayer
(`AnemoneSway`) and the crawlers and walkers (crab, octopus, brittle star and others, which are travel) are not
used in the diorama and were not made editor-safe.

## Camera viewpoints

Four `Camera3D` nodes: `Bench/CamBench` (bench close-up), `Vignette/CamVignetteWide`, `Vignette/CamSubThreeQuarter`
and `Vignette/CamSeabedClose`. Select one and toggle the editor's **Preview** checkbox (the viewport's camera
button) to look through it. Move a camera, then save the scene to keep the viewpoint.

## Where the scout goes

`Vignette/ScoutSlot` (a `Marker3D`) marks the scout's place (#2086). Until its model lands, `Vignette/Sub` is a
primitive capsule in `hull_metal`. Instance the scout as a child of `ScoutSlot` and remove or hide the stand-in.

## Tuning materials: override first, commit when happy

1. **Experiment with an override.** Select a mesh, and in the inspector set a per-surface **Surface Material
   Override** (or the node's **Material Override**) with a copy of the role material. The shared role `.tres` is
   untouched; to undo, clear the override.
2. **Generated assets.** To reach the meshes inside an instanced generated scene, right-click the instance and choose
   **Editable Children**, or set a **Material Override** on the instance (it covers every surface).
3. **Commit.** When happy, in the inspector open the override material's menu and choose **Save As**, saving over
   `assets/palette/roles/<role>.tres`. Git is the undo: the diff shows the change and a revert takes it back.
4. **Never save generated scenes.** Editable Children changes to an asset scene are not saved there: generated files
   are never hand-edited (CLAUDE.md). Change the build script in `tools/cadkit/scenes/` and run `cadkit build`
   instead. Overrides you leave in `lookdev.tscn` itself are fine, but clear them before committing.

## See also

The interior look-dev scene of #2079, `assets/palette/lookdev/look_dev.tscn`, does the same job for the sub's interior.
Target renders: `assets/media/render_style/`.
