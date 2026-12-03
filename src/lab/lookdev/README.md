# Look-dev diorama

`lookdev.tscn` is a scene for tuning the game's look in the **Godot editor viewport**. It renders with the game's own
materials, shaders and `WorldEnvironment` settings (tonemap, glow, fog), so a change you make here is a change in the
game. No custom editor tooling.

## Opening it

Open `res://src/lab/lookdev/lookdev.tscn` in the editor (FileSystem dock, double-click). Do not run it as the game.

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

Depth absorption and ambient come from global shader parameters that `SurfaceLighting` sets at runtime, so in the
editor they sit at defaults. Depth control in the editor is a separate arc.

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

The interior look-dev scene of #2079, `src/lab/look_dev.tscn`, does the same job for the sub's interior.
Target renders: `assets/media/render_style/`.
