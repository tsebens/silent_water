# Terrain Lab

An editor plugin for tuning the generated dive-site terrain. It adds a **Terrain Lab** tab beside 2D, 3D and Script (enabled in Project Settings, Plugins). It runs the same generator the game uses on the same input Resources, so what you tune here is what the dive gets.

## Layout

- **Left:** the configuration dropdown with **Save as…**, **Save** and **Delete**, the seed with **Randomize**, the **Run**, **Randomize + run** and **Preview** buttons (which show their current hotkeys), then the input tree: map preset, landform, erosion, feature identification, layout and gates, the network tuning, and the sites list. Every edit writes to the live inputs.
- **Centre:** the map view with the layer toggles above it and a hover readout below it.
- **Right:** the results panel for the last run.

In the map view the camera orbits by default: middle-drag orbits around a pivot, Shift+middle-drag pans, the wheel zooms toward the pivot, and F or a double-click puts the pivot on the terrain under the cursor. **Tab** swaps to the fly camera (WASD moves, Q and E go down and up, Shift is fast, holding the right mouse button looks around) and back, keeping the view where it is. A new run keeps the camera; only the first map, or one of a different size, snaps it to the default view (Alt+Home resets it by hand). The previous map stays, marked stale, until the new one arrives. Hovering the map reads out depth, slope, sediment, territory membership and the distance to each feature, and names the network line or junction within 25 m of the cursor (gauge, live or dead, length, the junctions it joins).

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

A configuration is a `TerrainConfiguration` resource: the map preset, rules, station list, sites source and size, the network tuning, and the seed. A configuration saved before the network stage loads with the default `NetworkTuning`, which is what the game uses. They are kept as `.tres` files in `addons/terrain_lab/configurations/` (commit them like any other content).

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
| formations | The rock formations (M36): a red ribbon along each guide (the line its slab will stand along), white ticks out to the face's foot every 20 m, and a red post at each guide's first sample |
| network | The network layout. Each line is a ribbon by gauge: field yellow and 5 m wide, trunk orange and 8 m, hub magenta and 12 m (far wider than the cable, so it reads from above). A dead line is black, with a red cross and post at a break. Each junction is a disc over its footprint with a post (taller for a bigger junction) and a tick along its facing. A green post marks each power source |
| route_markers | A short post at every route marker along the lines: cyan on a live line, red on a dead one |
| markers | The start point and the apex seed |

Toggles are remembered per machine.

Two toggles draw nothing themselves:

- **decorations**: the game's decoration (boulders, rock litter, biotic props, vents) in the preview, and in the map view while **full_build** is on.
- **full_build** (#2392), off by default: each run's map is also built in the map view as the preview builds it (`TerrainLabDiveBuild`): the 2 m detail ground filling in nearest the start first, decoration within 100 m of the orbit pivot, the cables, vaults and power plant, the sensor array and the pad outlines. The macro mesh hides under it, and the lines and overlays still draw on top. It costs a few seconds a run, and a new run replaces a build still filling in. While a build stands, the editor's `water_view_strength` and `water_absorb_strength` globals are set to the Lab's 5 % and 10 %, as in the preview, so deep ground stays readable; they go back to 100 % when it is switched off. Those globals are shared, so other 3D views in the editor see the lighter water meanwhile.

## Formations stage

After the late gate, the run finds the cliff faces that will carry a carved rock formation (`RockFormations`, the same call the generator makes), from the finished heights, the landforms (for the seamounts), the feature fields (for the chasms), the placed sites and the **Formation** group of the rules. Then it cuts the seabed back to the rock (`RockCut`, stage `rock_cut`): the ground in front of and under each formation is lowered so the carved slab stands clear of it; the heights every later layer shows are the cut ones. **Cut** in the Formation group turns it off, and **Carve** picks the carve style its profiles follow (the blend preset when empty). Editing a formation rule re-runs these two stages and the network. Turn on the **formations** layer to see the guides.

**Drape boxes** (in the Formation group; a debug view for the drape spike, #2484) drapes the carve onto the land and draws each formation as the boxes of its straight pieces in place of the carved rock, each box yellow, magenta or green in turn so neighbours differ, with no fallen rock or rim cap. The cut follows the draped boxes too. Use it with **full build** on, or in the preview, to see how the boxes fit the terrain.

## Network stage

The last stage of a run is the network layout (`NetworkStage`, the same call the generator makes), from the placed sites, the finished heights, the feature fields, the **Network** group of the input tree and the seed. Editing a network parameter re-runs only this stage. The results panel has a **Network** section: junctions by size, lines and total length by gauge, dead lines (breaks and faulted breakers), route markers, sources, the longest line and the steepest 10 m of any line. The Lab passes no plants or composed work, as the generator does not yet either, so the sources are the external trunks.

The preview builds the network as a dive does (#2391): every cable on the ground with its armour bands, the junction vaults and the power plant. It also builds the structures a dive places: the scan objective's sensor array on its pad, and an orange pad outline with a post at every other placed site (station sites have no buildings in a dive yet). A map that fails a gate after its ground is made has no network; the preview's hint line then says where it stopped (`[stopped at late_gate: no network]`).

## Preview

**Preview** (Alt+P) writes the current configuration and seed to a handoff file and runs the preview scene in a separate window: the same map with the game's water pass, absorption, light presets and palette, and an orbit camera like the map view's (middle-drag, Shift+middle-drag, wheel, F or double-click for the pivot; **Tab** swaps to the fly camera: WASD, Q/E, Shift, hold right mouse to look; **Home** resets, and the preview reopens where you left it when the configuration is unchanged; **N** switches day and night; the preview draws only 5 % of the game's water fog and 10 % of its depth darkening, so deep terrain stays readable: **G** cycles between those Lab defaults and the game's full values (100 % and 100 %), **[** and **]** step the fog, **-** and **=** step the darkening, and the hint line shows the current values; **Escape** quits).

The preview builds the dive as the game does, through `TerrainLabDiveBuild` (`dive_build.gd`). The ground (#2390): a `TerrainSite` on the game's terrain material, its 2 m detail tiles (fine rock, crags, strata, scree) filled in on the worker pool nearest the start first, with the hint line counting them (`[detail 120/400]`, then `[detail done]`). Until a tile is in, its area shows the 10 m macro ground. With the **decorations** layer toggled on in the Lab (or **B** in the preview), the game's decoration (boulders, rock litter, biotic props, vents) streams in within 100 m of the orbit pivot, or of the camera when flying, as it does around the sub in a dive. The rock formations (M36.5, `RockFormationStream`), with the fallen rock at their foot (M36.6, `RockFall`) and the rim cap of slabs behind each chasm wall's top (M36.7, `RockRim`), stream in the same way within 350 m of the pivot or camera, built on the worker pool; nothing in the Lab collides, so they get no collision there. `tests/lab_preview_shot.tscn` waits for them before each view. `tests/lab_preview_shot.tscn` renders a review sheet of the default configuration's full build.
