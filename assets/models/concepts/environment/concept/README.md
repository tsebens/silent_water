# Environment concept art

Guidance for dressing the seabed (rocks, corals, plants, clustering, density) and for how natural ground looks under the crew's and the network's lights (#2301). The prompts are in [`../scenes.yaml`](../scenes.yaml): one shared style block, then a prompt per scene.

All 35 images are exploration rounds on Nano Banana 2.1, committed as they came. None has been re-made on Pro, and no key images are selected yet. Structures and the submarine in the lit scenes are the model's inventions: read those images for light, not for design.

## Round one: depth bands and biomes

| Image | Band | Biome | Landform |
| --- | --- | --- | --- |
| `bank_top_reef.png` | Sunlit, 15 m | Reef | Shallow bank top |
| `bank_kelp_edge.png` | Sunlit, 20 m | Hard ground | Bank edge |
| `bank_seagrass_flat.png` | Sunlit, 10 m | Sediment plain | Shallow bank top |
| `bank_flank_wall.png` | Twilight, 60 m | Hard ground | Steep flank |
| `shelf_sediment_plain.png` | Twilight, 90 m | Sediment plain | Shelf |
| `channel_fan.png` | Twilight, 80 m | Sediment plain | Channel mouth |
| `hard_ground_crags.png` | Dim, 180 m | Hard ground | Ridge |
| `seamount_summit.png` | Dim, 150 m | Reef | Seamount peak |
| `chasm_rim.png` | Dim, 220 m | Hard ground | Chasm rim |
| `chasm_wall_dark.png` | Dark, 380 m | Hard ground | Chasm wall |
| `mud_flat_basin.png` | Dark, 450 m | Mud flat | Basin floor |
| `vent_field.png` | Dark, 420 m | Vent field | Valley floor |

## Round two: warm natural colour

Life in the reds, oranges, yellows and pinks it has in nature, on cool rock and sediment. A `warm_` image with the name of a round-one scene is a repaint of it with the same camera.

- `warm_bank_top_reef.png`, `warm_bank_kelp_edge.png`: the sunlit band.
- `warm_bank_flank_wall.png`, `warm_shelf_sediment_plain.png`: twilight, where the water mutes warm colour with distance.
- `warm_seamount_garden.png`: a new seamount summit at 150 m, under the viewer's light.
- `warm_mud_flat_basin.png`: 450 m; colour shows only inside the white beam.

## Round two: artificial light in the dark

- `light_white_vs_red_wall.png`: `chasm_wall_dark.png` relit with the sub's red stealth light. Compare the two.
- `light_sub_white_reef_wall.png`: the sub's white work lights on a wall at 350 m.
- `light_amber_station_edge.png`: amber neon and windows spilling onto natural ground beside a station.
- `light_cable_markers_mud.png`: amber route markers along a cable across the mud flat.
- `light_red_beacon_crags.png`: a red beacon on a ridge.
- `light_orange_junction.png`: orange work lamps at a cable junction.
- `light_mixed_vent_field.png`: white work lights in front, amber markers and a station behind.

## Round three: atmosphere

Rounds one and two read flat beside film stills of lit deep water. The `atmosphere_note` in `scenes.yaml` names what was missing: thick, silty water in which every light glows and tints the water around it; a faint teal ambient in place of flat black; lights at several distances; warm light against cool dark; a dark foreground, a lit middle and haze behind; built things small against the landscape. An `atmos_` image is a repaint of the scene named beside it, unless marked new.

| Image | Repaint of |
| --- | --- |
| `atmos_chasm_wall_white.png` | `chasm_wall_dark.png` |
| `atmos_cable_markers_amber.png` | `light_cable_markers_mud.png` |
| `atmos_station_edge.png` | `light_amber_station_edge.png` |
| `atmos_red_beacon.png` | `light_red_beacon_crags.png` |
| `atmos_vent_field.png` | `light_mixed_vent_field.png` |
| `atmos_ridge_worklight.png` | `hard_ground_crags.png` |
| `atmos_shelf_twilight.png` | `shelf_sediment_plain.png` (daylight only) |
| `atmos_kelp_edge_dusk.png` | `warm_bank_kelp_edge.png` (daylight only) |
| `atmos_divers_mud_flat.png` | new: divers crossing a mud flat toward a station |
| `atmos_sub_red_chasm.png` | new: the sub on red lights among rock stacks |

The faint teal ambient in these departs from the design doc's "no ambient light at depth". Whether the game takes it up is undecided.

## What the rounds suggest

- Life gathers on rock (boulders, ledges, channel walls); soft sediment carries loose fields of sea pens and little else.
- Below about 200 m colour exists only where light is brought, so life near infrastructure and along routes is what will be seen in colour.
- Warm colours pay off under white light. Amber and red sources flatten everything to their own hue.
- The palette's natural roles are cool blues and greens today; warm natural roles are Tristan's call ([`docs/palette.md`](../../../../../docs/palette.md)).
