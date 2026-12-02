# Terrain Lab

An editor plugin for tuning the generated dive-site terrain. It adds a **Terrain Lab** tab beside 2D, 3D and Script (enabled in Project Settings, Plugins). It runs the same generator the game uses on the same input Resources, so what you tune here is what the dive gets.

## Layout

- **Left:** the configuration dropdown with **Save as…**, **Save** and **Delete**, the seed with **Randomize**, the **Run**, **Randomize + run** and **Preview** buttons (which show their current hotkeys), then the input tree: map preset, landform, erosion, feature identification, layout and gates, and the sites list. Every edit writes to the live inputs.
- **Centre:** the map view with the layer toggles above it and a hover readout below it.
- **Right:** the results panel for the last run.

In the map view the camera orbits by default: middle-drag orbits around a pivot, Shift+middle-drag pans, the wheel zooms toward the pivot, and F or a double-click puts the pivot on the terrain under the cursor. **Tab** swaps to the fly camera (WASD moves, Q and E go down and up, Shift is fast, holding the right mouse button looks around) and back, keeping the view where it is. A new run keeps the camera; only the first map, or one of a different size, snaps it to the default view (Alt+Home resets it by hand). The previous map stays, marked stale, until the new one arrives. Hovering the map reads out depth, slope, sediment, territory membership and the distance to each feature.

## Hotkeys

Defaults come from `shortcuts.gd` (`TerrainLabShortcuts.DEFAULTS`). They use Alt so they do not collide with the editor's own Ctrl and F-key bindings, and they apply in the Terrain Lab tab.

| Action | Default |
| --- | --- |
| Run the pipeline | Alt+R |
| Randomize the seed and run | Alt+Shift+R |
| Snap the camera to the default view | Alt+Home |
| Open the preview scene | Alt+P |

The registry refuses a rebinding that another action already holds. Bindings are stored per machine.

## Saving and applying configurations

A configuration is a `TerrainConfiguration` resource: the map preset, rules, station list, sites source and size, and the seed. They are kept as `.tres` files in `addons/terrain_lab/configurations/` (commit them like any other content).

- **Save as…** writes the live inputs under a new name (a name already taken is refused) and selects it.
- **Save** overwrites the selected configuration with the live inputs. It does nothing useful with `(unsaved)` selected; use Save as first.
- Picking a name in the dropdown **applies** it: the saved preset, rules, stations and seed replace the live inputs.
- **Delete** removes the selected file.

The `default` configuration is the starting point.

## Layers

The depth tint is always on. These toggles are drawn over it, in this order:

| Layer | Shows |
| --- | --- |
| sediment | Sediment thickness, stronger where it is thicker (relative to the thickest cell) |
| rock | Bare rock (sediment under 0.5 m) against sand-covered ground |
| territory | The apex's territory |
| cliff, vent, cave, chasm | A heat map of the distance to the nearest feature of that kind: hot within reach, fading to nothing at 300 m. Nothing is drawn where the map has none |
| candidates | The candidate mask for the station chosen in the dropdown beside the toggles |
| contours | Height contours every 25 m |
| placements | A footprint circle for each placed station |
| markers | The start point and the apex seed |

Toggles are remembered per machine.

## Preview

**Preview** (Alt+P) writes the current configuration and seed to a handoff file and runs the preview scene in a separate window: the same map with the game's water pass, absorption, light presets and palette, and an orbit camera like the map view's (middle-drag, Shift+middle-drag, wheel, F or double-click for the pivot; **Tab** swaps to the fly camera: WASD, Q/E, Shift, hold right mouse to look; **Home** resets, and the preview reopens where you left it when the configuration is unchanged; **N** switches day and night; the preview draws only 5 % of the game's water fog and 10 % of its depth darkening, so deep terrain stays readable: **G** cycles between those Lab defaults and the game's full values (100 % and 100 %), **[** and **]** step the fog, **-** and **=** step the darkening, and the hint line shows the current values; **Escape** quits). The detail pass is not run, so fine rock and scree are absent.
