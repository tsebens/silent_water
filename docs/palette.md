# Palette

The game's colours, and how they reach assets and code. Decided with Tristan on #348 (2026-11-25); the work is M13
(#358).

## How it is built: swatches, roles, assets

1. **Swatches** are named colours in one Godot resource, `assets/palette/palette.tres` (class `Palette`). Each is
   either **paint** (a surface colour) or **light** (a colour something emits). A light swatch's brightness comes
   from the energy it is used at, not from its value.
2. **Roles** are shared materials, one per job: `assets/palette/roles/<role>.tres` (class `RoleMaterial`, a
   StandardMaterial3D). A role names its swatches (`swatch` for the surface, `glow` for what it emits, `stripe` for a
   second stripe colour) and adds its finish (roughness, metal, transparency, emission energy). It stores no colour
   values, only swatch names.
3. **Assets name roles, never colours.** A generated mesh's surfaces are named after roles, and on import the shared
   post-import script gives each surface the shared role material. Code asks for a swatch by name:
   `Palette.main().color(&"light_readout")`.

4. **World roles absorb, interior roles don't.** A role is either an interior role (`RoleMaterial`, a
   StandardMaterial3D) or a world role (`WorldRoleMaterial`, a ShaderMaterial with the same `swatch`, `glow`, `stripe`,
   `stripe_width` and `opacity` settings). The sun reaches a world surface through the water above it, so a world
   role multiplies directional light by `absorb(depth of the fragment)` (`src/world/water_light.gdshaderinc`, mirrored
   by `WaterLight`): red is gone by 50 m, the rest by 200 m, and every world surface is black below that, whatever
   depth the sub is at. Spot and omni lights (the sub's headlights, lamps) are not absorbed. Environment ambient is off on
   world roles and replaced by the preset's ambient times `absorb(depth)`. Emission is not absorbed. Fragment depth
   is world y below the physics surface (y = 0). The sun lights only the world's light layer, so it never lights the
   cabin. **World roles:** `fish_*`, `herring_*`, `sea_anemone_*`, `angelfish_*`, `blue_tang_*`, `clownfish_*`, `octopus_*`, `anemone_*`, `creature_*`, `organic_*`, `seaweed_*`, `seagrass_*`, `kelp_*`, `lanternfish_*`, `sailfish_*`, `shark_*`, `stingray_*`, `anglerfish_*`, `concrete*`
   and `infra_*`, plus the terrain, boulders, vents and apex monster built in code (`WorldRoleMaterial.make`). A role
   used both inside and outside the sub is split in two (`infra_metal` is a world role; the valve wheel's pipe is the
   interior `pipe_metal`).

**To change a shade,** edit one swatch: open `palette.tres` in the inspector, or call `Palette.main().set_color()`.
Every role that uses the swatch, and every asset with that role, follows at once, in the editor and in the game, with
no rebuild or re-import. **To change a rule** ("levers are yellow"), point the role at another swatch. **To add a
colour,** add a swatch, then a role if assets need it.

`uv run --project tools/cadkit cadkit palette` prints every swatch with its current value and every role with its
swatches. `cadkit palette --sheets` renders the swatch sheets below.

## Rules

- **Interaction is orange.** Control interfaces, the frames and guards around controls, lockers, weapons, crew suits
  and diver gear: anything that tells a player "you can use this".
- **Large levers are yellow.** Switches, selectors, knobs and trackballs are **light grey**, lighter than the hull
  metal. **Buttons are red.** Label plates are **aluminium**, with dark text. Hazard stripes are yellow and black.
- **Information is neon cyan on black:** readouts, charts, maps, gauge marks and needles. The band of bright,
  saturated cyan (hue 165 to 195 degrees, saturation and value above about half) is **reserved for information**.
  Nothing else may use it; a unit test checks the palette (`tests/unit/test_palette.gd`).
- **Two reds, two jobs.**
  - `light_stealth_red` is the stealth light: dim and rusty. It is gameplay (the design doc's red light).
  - `gauge_mark_orange` and `gauge_mark_red` are the reference lines on a gauge track (#1999).
  - `light_alarm` is emergency and alarm: bright. It is also the threat colour.
- **Indicator states** are green, yellow and red: `indicator_ok`, `indicator_warn`, `indicator_alarm`, and
  `indicator_off` for an unlit lens. **Sonar contacts** use the same three (#359): yellow unknown, green friendly or
  infrastructure, red threat.
- **Map markers and pins are neon purple** (`map_marker`): outside the indicator colours and clear on a black and cyan
  chart.
- **Creatures**

| Role | Swatches | For |
| --- | --- | --- |
| `fish_back` | `fish_slate` | A fish's darker blue-grey back |
| `fish_flank` | `fish_silver` | A fish's pale silver flank and belly |
| `fish_fin` | `fish_fin_smoke` | A fish's fins and tail |
| `fish_orange` | `clown_orange` | A clownfish's orange body and fins |
| `fish_white` | `fish_white` | A clownfish's white bands |
| `fish_blue` | `fish_blue` | An angelfish's blue bands and fin edges (new swatch, a mid blue clear of the information cyan) |
| `fish_yellow` | `tang_yellow` | An angelfish's yellow body and fins |

**Fibrous plant roles (M28.19, #1775).** The giant kelp, bullwhip kelp, bladderwrack, seaweed clump and seagrass each have their own `<asset>_<part>` roles on the fibrous family (fibres run up, +Y; tiling 0.4 to 0.5 m on the kelps, 0.05 to 0.06 m on the small plants), on the existing swatches: `giant_kelp_{holdfast,stipe,blade_olive,blade_gold,bladder}`, `bullwhip_kelp_{holdfast,stipe,blade_olive,blade_gold}`, `bladderwrack_{holdfast,frond,bladder}`, `seaweed_clump_{stipe,frond,bladder}`, `seagrass_{blade,blade_olive}`. Blade and frond roles carry a lighter vein mask (`pattern`). `seagrass_sand` stays a flat pad with no surface. The legacy `kelp_*`, `seaweed_*` roles are unchanged and still used by other assets. The seaweed clump is smooth-shaded.

**Reef fish roles (M28.11, #1767).** The angelfish, blue tang, clownfish and herring each have their own `<asset>_<part>` roles on the shared swatches above, so their patterns tune per asset; the `fish_*` roles stay for the other fish. Body roles use the scales family (tailward, -Z, tiling 0.035 to 0.05 m): `herring_body`, `angelfish_body`, `angelfish_band`, `blue_tang_body`, `blue_tang_marking` (`organic_black`), `clownfish_body`, `clownfish_band_white`, `clownfish_band_edge` (`organic_black`). `herring_body` is silver with a `fish_slate` gradient mask from belly to back (countershading); the herring's back and flank are one role. Fins and eyes are plain: `*_fin`, `*_fin_blue`, `*_fin_yellow`, `*_fin_white/black/orange`, `angelfish_eye`, `herring_eye`.

**Porous roles (M28.16, #1772).** The sea fan, sea pen, barrel sponge, glass sponge and vase sponge each have their own roles on the porous family (tiling 0.08 to 0.3 m) with a texture-mask dapple in a second swatch: `sea_fan_body` (`coral_tan`, dappled `star_ochre`), `sea_fan_stem` and `sea_pen_bulb` (`organic_umber`, `stipe_brown`), `sea_pen_body` (`coral_tan`, `polyp_cream`), `barrel_sponge_body` and `vase_sponge_body` (`sponge_amber`), `barrel_sponge_base` (`organic_umber`), and the pale glass sponge's `glass_sponge_top` (`fish_white`) and `glass_sponge_base` (`fish_silver`) with low relief. The legacy `fish_white`, `organic_ochre` and `organic_jelly_bell` roles are unchanged.

**Jelly roles (M28.17, #1773).** The six jellies have their own roles on the gelatinous family (the glowing crystal jelly's lights on spotted glow, keeping `light_ok`): `atolla_bell` (`atolla_red`, maroon radial streaks), `atolla_band`, `atolla_ring`; `nettle_bell`, `nettle_arm` (`nettle_maroon`); `cauliflower_bell` (`life_violet`, milk spots), `_arm`, `_tip`, `_filament`; `crystal_bell` (`jelly_milk`, opacity 0.12 as before), `crystal_fine`, `light_crystal`; `lions_mane_bell` (`mane_crimson`), `lions_mane_frill`; `moon_bell` (`jelly_milk`, teal streaks), `moon_ring`, `moon_arm`. `organic_jelly_bell` stays for the vase sponge.

**Handrail roles (M38.7, #2496).** The reusable handrail has a role per named part, all world roles: `handrail_top`, `handrail_post`, `handrail_mid` (swatch `signal_yellow`, new) and `handrail_kick` (`infra_metal`). The look `signal_yellow` (signal-yellow paint wearing to bare steel) is for the yellow roles once the parts are baked. All are starting values for Tristan to tune.

**Infrastructure** is concrete and metal, lighter than real so it reads against the dark. Its lights are neon
  **amber, yellow and red**; blue and green would vanish against the water.
- **The sub's interior** is brighter on average than the world outside, so the two never blur together. Its light is
  dim and warm: bright enough to tell colours apart, only just.
- **Screens that are off** are near black. **Glass** is nearly clear, with a little rim light.
- **Light swatches are lights, everything else is paint.** Few things emit: lamps, readouts, markers, neon strips.

**Under red light, colour coding collapses** (see the stealth red sheet): orange, yellow, red and grey all read as the
same reds, while emitted colours still read. Controls must also be told apart by **shape and position**, never by paint
colour alone.

## Per-asset material overrides (Import dock)

To change the material of one surface of one generated asset without touching its build script: double-click the
`.glb`, Advanced Import Settings, Materials, pick the surface, **Use External**, and choose a `.tres` (another role's,
or a custom material). It is saved in the GLB's `.glb.import`, keyed by the surface's material name (its role).
`VertexColorFix` leaves any surface whose material is an external resource exactly as it is. `cadkit build` never
overwrites an existing `.import`, so the override survives rebuilds as long as the build script keeps the role name;
`cadkit verify` warns (it does not fail) on an override naming a surface the GLB no longer has.

Tristan owns the role `.tres` files, the look-dev scene and these overrides; agents own geometry and the default role
of each part, and do not change the former without being asked (`docs/asset_process.md`, section 6.8). To tune a role
and see it on every shape at once, open `res://assets/palette/lookdev/look_dev.tscn`: each interior role on labelled samples, a
cockpit corner, a station and a seat, under switchable cabin, stealth-red and work light (keys 1, 2, 3).

## Baked maps and automatic MaterialInstances (M13.28, #2132)

A part (a GLB named `<part>.glb`) with `<part>_normal.png`, `<part>_ao.png` and `<part>_edges.png` beside it gets, for
each surface named after a role that has a look, `materials/<part>_<role>.tres` next to the GLB: a `MaterialInstance`
whose parent is the look and whose overrides are the three maps (`baked_normal`, `ao_map`, `edge_map`). A role has a
look when `assets/palette/looks/<role>.tres` exists, or it is in `VertexColorFix.ROLE_LOOKS`. `hull_metal` takes the grey
coat (`coat_grey`) on a part that also has the packed `<part>_wear.png`, and `painted_steel` on one that does not (#2405). The import creates the
file only when absent and never overwrites it, so tweaks in the Inspector last. If the maps are not imported yet the
surface keeps its role material until the next import. Parts without all three maps are unchanged, and an Import-dock
override still wins.

### Looks and MaterialInstance (M13.33, #2137)

A **look** is a `ShaderMaterial` on the shared wear shader (`wear_blend.gdshader`) in `assets/palette/looks/`: `painted_steel`
(hull and panel paint wearing to bare steel), `orange_paint` (`control_interface`) and `dark_paint` (`interior_dark`,
`trim_black`). It holds a base surface, a worn surface, and the wear knobs: `edge_lo`/`edge_hi`/`edge_strength` (where the
baked edge mask starts and ends wear), `base_wear`, `ao_protects`, the noise `breakup_strength` (patchy, not an even band)
and the `show_mask` debug view. Paint colours come from palette swatches. The worn surface is the same worn metal
the sub's coats wear down to (#2388): the surface `polished_steel` (`assets/palette/textures/`), laid on in model space and fully metallic, and
the paint fades into it across the edge band. Tristan owns the looks.

`bare_steel` is `painted_steel` worn through everywhere (a `MaterialInstance` of it with `base_wear` 1): bare steel a hand polishes, as on the ladder's rungs (#2406).

The sub's paint finishes are looks too: `coat_grey`, `coat_ochre` and `coat_dark`, on `assets/palette/shaders/edge_wear_paint.gdshader`
(#2388). A part's material is a `MaterialInstance` of one that overrides only `wear_map` (`tools/template_fit/godot_export.py`
writes them for the sub). A cadkit part takes one by naming it for a role in its build script (`blender_bake.set_looks`,
`docs/asset_process.md` 8.4; the docking collar's flange uses `coat_grey`). Any asset group may use any look.

`plate_steel` is a **draft** for steel on seabed structures (heavy grey paint wearing to rust, not to bright metal),
on its own shader, `assets/palette/shaders/steel_wear.gdshader`. That shader samples in object-space metres (as the
concrete one does), so the paint grain stays the same size on a hatch and on a twenty-metre bottle and no per-asset
`tile` is needed. Rust comes in patches (`rust_cover`, `rust_patch_m`), gathers on baked edges and in creases
(`rust_edges`, `rust_crevice`) and runs down walls (`rust_runs`); a primer rim shows round each patch (`primer_rim`);
silt settles on up-facing steel (the `silt` group). `debug_view` shows each mask. The baked structures' steel and the automated lab's pod use it
(`tools/structure_kit/structures.yaml`); it is Tristan's to tune or replace.

Concrete has looks as well, on `assets/materials/shaders/concrete_wear.gdshader` (`tools/kiln_spike/README.md`, "The power
plant"): `concrete_cast` (board-marked, cast in place), `concrete_panel` (steel-panel formed, the plant hall's walls) and
`concrete_cast_dark` (a `MaterialInstance` of `concrete_cast` with a darker `base_tint`, for the `concrete_dark` role). Every
baked concrete structure's materials are instances of these that add only the structure's three maps, so tuning one
look retunes every vault, cube and hall. The structure pipeline writes those instances from
`tools/structure_kit/structures.yaml` (`tools/structure_kit/README.md`); by default `concrete` takes `concrete_cast` and
`concrete_dark` takes `concrete_cast_dark`.

`MaterialInstance` (`src/palette/material_instance.gd`) is a `ShaderMaterial` that **inherits** from another: `parent` is a
look or another instance (they nest) and `overrides` holds only what differs, typically an asset's three baked maps
(`baked_normal`, `ao_map`, `edge_map`). It uses the parent's shader and parameters, refreshes when anything up the chain
changes (so a tuned look reaches every asset live, in the editor and in game), refuses a parent that loops, and saves as the
parent plus the overrides. Editing a parameter on an instance in the Inspector records an override (revert arrow to undo it;
`clear_override(name)` in code). Read values with `get_parameter(name)`, not `get_shader_parameter`. Assets get their
instances automatically at import (above); the route and its walkthroughs are in `docs/asset_process.md`, 8.4. The layout of
looks, textures and per-asset files is `assets/palette/README.md`.

## Swatches

Values live in `palette.tres` and will be tuned; run `cadkit palette` for the current ones. Proposed values, for
Tristan to tune, are: `env_water`, `life_jade`, `infra_metal_light`, `sub_control_grey`, `sub_aluminium`, `sub_screen_off`, `sub_glass`, `info_black`, `light_marker`, `light_ok`, `light_warn`, `light_alarm`, `light_work_white`, `light_cabin`, `light_stealth_red`, `light_infra_red`.

| Paint swatch | What it is |
| --- | --- |
| `fish_slate`, `fish_silver`, `fish_fin_smoke`, `clown_orange`, `fish_white`, `tang_yellow`, `organic_black`, `octopus_umber`, `octopus_teal`, `sucker_cream`, `squid_rose`, `star_ochre`, `coral_tan`, `polyp_cream`, `organic_umber`, `sponge_amber`, `urchin_purple`, `jelly_milk`, `nettle_maroon`, `mane_crimson`, `atolla_red`, `stipe_brown`, `mussel_shell` | Organics' own paint (M28.10, #1766), approved on #1727: organic roles no longer borrow `sub_*`, `infra_*` or `info_*` swatches. Not every swatch has a role yet (`coral_tan`, `polyp_cream`, `sponge_amber`, `urchin_purple`, `jelly_milk`, `nettle_maroon`, `mane_crimson`, `atolla_red`, `mussel_shell`) |
| `creature_rust` | Creatures: muted rust-brown (the crab's carapace and legs) |
| `creature_bone` | Creatures: bone (the crab's claws and underside) |
| `creature_lilac` | Creatures: pale lilac-grey (the giant isopod's shell) |
| `env_abyss` | Background: the darkest water, far fog |
| `env_deep` | Background: deep water; the ocean fog colour |
| `env_teal` | Background: lit water, near fog |
| `navball_sky` | The navball's upper hemisphere: a mid-dark blue, lighter than navy and darker than the `light_readout` cyan, so the numbers stand out |
| `env_water` | Ocean water, before light sources modulate it |
| `sky_day` | The daytime sky overhead, taken from the blue above the waves in `assets/media/water_palette_reference.png`; the horizon haze and surface reflection derive from it |
| `floor_sand` | Sea floor: light sand |
| `floor_silt` | Sea floor: dark silt (deliberately kept at the old muted teal-grey value, 0.196 / 0.294 / 0.290; it no longer follows `env_teal`, which lifted to lit turquoise, because silt is sediment and must stay dark and dull) |
| `floor_rock` | Sea floor: rock |
| `floor_rock_light` | Sea floor: weathered rock |
| `floor_rock_black` | Sea floor: dark rock |
| `floor_mud` | Sea floor layer: mud (deep, fine sediment; a shade lighter than silt so the texture reads) |
| `floor_gravel` | Sea floor layer: gravel and scree |
| `floor_cliff_rock` | Sea floor layer: steep cliff rock, darker than `floor_rock`. The terrain material (`TerrainMaterial`) tints its five layers with `floor_mud`, `floor_sand`, `floor_gravel`, `floor_rock` and `floor_cliff_rock`. Each layer also has its own roughness (`TerrainMaterial.layer_roughness`: silt smoother than sand, rock and cliff matte), judged in the terrain material lab ([`playtest.md`](playtest.md)). A biome can tint the floor where it lies: its `ground_tint` names a near-white swatch that multiplies the layer colours, blended by biome weight (`BiomeDef`, #2333); none is set yet |
| `vent_rust` | Hydrothermal vents: rust staining on chimneys, the lowest band (#1305) |
| `vent_ochre` | Hydrothermal vents: ochre staining, the middle band |
| `vent_sulphide` | Hydrothermal vents: pale yellow sulphide at the very top of a chimney. Vents are drawn by `VentMaterial` with `floor_rock_black` and `floor_rock` for the rock itself |
| `life_violet` | Organic life: bright, cool, near neon |
| `life_magenta` | Organic life |
| `life_coral` | Organic life |
| `life_jade` | Organic life. Replaces #0EBAAA, which sat in the information band |
| `life_peach` | Organic life |
| `flora_deep` | Flora: muted deep green |
| `flora_sage` | Flora: muted sage |
| `flora_pale` | Flora: pale yellow |
| `infra_concrete` | Infrastructure concrete, lighter than real so it reads against the dark |
| `infra_concrete_dark` | Infrastructure concrete, weathered |
| `infra_metal` | Metal: infrastructure and the sub's hull |
| `infra_metal_light` | Metal, lighter. The notes listed #6F6F78 twice |
| `sub_orange` | Interaction: control interfaces, lockers, suits, anything a player can use |
| `sub_yellow` | Large levers; hazard stripes |
| `sub_red` | Buttons |
| `sub_grey` | Interior panels |
| `sub_grey_dark` | Interior: dark panels, recesses, control base plates |
| `sub_black` | Interior: trim, bezels, fixings; hazard stripes |
| `sub_control_grey` | Switches, selectors, knobs: lighter than the hull metal |
| `sub_aluminium` | Label plates: light, so dark text reads |
| `sub_screen_off` | A screen that is off: near black |
| `sub_glass` | Glass tint (used nearly transparent) |
| `info_black` | Behind readouts, charts and gauges |

| Light swatch | What it is |
| --- | --- |
| `light_readout` | Information: readouts, charts, gauge marks. The reserved cyan band |
| `light_marker` | Map markers and pins: neon purple, outside the indicator colours |
| `light_photophore` | Bioluminescent photophores and the anglerfish lure: a cool mid blue, clear of the information cyan |
| `light_ok` | Indicator: on, safe, friendly contact |
| `light_warn` | Indicator: warning, unknown contact |
| `light_alarm` | Indicator and emergency: alarm, threat contact, emergency lights |
| `light_work_white` | External work lights: halogen white |
| `light_cabin` | Cabin light: dim warm white, bright enough to tell colours apart |
| `light_stealth_red` | Stealth light: dim, rusty red. Not the alarm red |
| `light_infra_amber` | Infrastructure neon: amber |
| `light_infra_yellow` | Infrastructure neon: yellow |
| `light_infra_red` | Infrastructure neon: red. The notes listed #A67A3C twice |

## Roles

**Sub interior**

| Role | Swatches | For |
| --- | --- | --- |
| `hull_metal` | `infra_metal` | The sub's bare metal, inside and out |
| `interior_panel` | `sub_grey` | Painted interior panels, console bodies, seats |
| `interior_dark` | `sub_grey_dark` | Dark panels, recesses, control base plates |
| `deck` | `sub_grey_dark` | Deck floors and the cockpit step |
| `upholstery` | `sub_grey` | Seat cushions and backs |
| `trim_black` | `sub_black` | Trim, bezels, bolts, rings, fixings |
| `control_interface` | `sub_orange` | Interaction: frames around controls, guards, lockers, anything a player can use |
| `lever` | `sub_yellow` | Large levers |
| `button` | `sub_red` | Buttons |
| `control_grey` | `sub_control_grey` | Switches, selectors, knobs, trackballs |
| `label_plate` | `sub_aluminium` | Label plates (dark text on them) |
| `hazard_stripe` | `sub_yellow`, stripes `sub_black` | Yellow and black hazard stripes |
| `crew_suit` | `sub_orange` | Crew suits and diver gear |
| `crew_band_1` | `sub_yellow` | Crew slot 1's colour band (upper arms of the suit) |
| `crew_band_2` | `fish_blue` | Crew slot 2's colour band |
| `crew_band_3` | `life_jade` | Crew slot 3's colour band |
| `crew_band_4` | `life_magenta` | Crew slot 4's colour band |
| `screen_off` | `sub_screen_off` | A screen that is off |
| `glass` | `sub_glass` | Glass: nearly clear, a little rim light |

**Crew bands (M18.71, #1910).** The four band roles are yellow, blue, green and magenta: four distinct hues, none in the reserved information cyan, and all clear of the suit's orange. They are separate roles so the crew-slot arc can swap a band's material per slot; no colour is in the mesh. **Suit assignment:** the suit body, straps and thruster trim are `crew_suit` (orange accents) on the `interior_panel` grey; joint covers and fixings are `trim_black`; the visor is `glass` with a dark `screen_off` backing; helmet LEDs are `lamp_work`. A band is paint, never a light.

**Information and indicators**

| Role | Swatches | For |
| --- | --- | --- |
| `readout_face` | `info_black` | Behind readouts: gauge faces, chart backgrounds |
| `readout_ink` | `info_black`, glows `light_readout` | Readout marks, needles, chart lines: glowing cyan |
| `map_marker` | `info_black`, glows `light_marker` | Map markers and pins |
| `indicator_off` | `sub_screen_off` | An indicator lamp's lens when it is off |
| `indicator_ok` | `info_black`, glows `light_ok` | Indicator lamp: on, safe, friendly |
| `indicator_warn` | `info_black`, glows `light_warn` | Indicator lamp: warning, unknown |
| `indicator_alarm` | `info_black`, glows `light_alarm` | Indicator lamp: alarm, threat; emergency lights |

**Light fixtures**

| Role | Swatches | For |
| --- | --- | --- |
| `lamp_work` | `info_black`, glows `light_work_white` | The face of an external work light |
| `lamp_cabin` | `info_black`, glows `light_cabin` | The face of a cabin light |
| `lamp_stealth` | `info_black`, glows `light_stealth_red` | The face of a stealth (red) light |
| `infra_lamp_amber` | `info_black`, glows `light_infra_amber` | Infrastructure neon strip: amber |
| `infra_lamp_yellow` | `info_black`, glows `light_infra_yellow` | Infrastructure neon strip: yellow |
| `infra_lamp_red` | `info_black`, glows `light_infra_red` | Infrastructure neon strip: red |

**Infrastructure**

| Role | Swatches | For |
| --- | --- | --- |
| `concrete` | `infra_concrete` | Infrastructure concrete |
| `concrete_dark` | `infra_concrete_dark` | Infrastructure concrete, weathered |
| `infra_metal` | `infra_metal` | Infrastructure metal |
| `infra_metal_light` | `infra_metal_light` | Infrastructure metal, lighter |

**Organics**

| Role | Swatches | For |
| --- | --- | --- |
| `organic_ochre` | `star_ochre` | Upper side of cadkit organics (the sea star). |
| `sea_star_top`, `sea_star_under`, `brittle_star_dark`, `brittle_star_light`, `urchin_body`, `cucumber_body`, `cucumber_tentacle`, `cucumber_mouth`, `feather_star_body`, `feather_star_dark` | `star_ochre`, `organic_umber`, `octopus_umber`, `creature_bone`, `urchin_purple`, `creature_rust`, `star_ochre`, `floor_rock_black`, `star_ochre`, `floor_rock_black` | Per-asset roles on the spiny family (M28.20); the bodies pattern toward `polyp_cream`, `creature_bone`, `creature_lilac` or `star_ochre` at the tips |
| `tube_worm_tube`, `tube_worm_band`, `tube_worm_plume` | `fish_white`, `creature_bone`, `life_coral` | Tube worms, on the smooth-skin family (M28.20) |
| `organic_umber` | `organic_umber` | Undersides of cadkit organics, and the anglerfish body. |
| `organic_cavity` | `floor_rock_black` | The mouth and body cavities of other organics (the darkest existing umber); the anglerfish has its own `anglerfish_cavity` |
| `anemone_column` | `env_teal` | The sea anemone's column, base and oral disc |
| `anemone_tentacle` | `flora_sage` | The sea anemone's tentacles (the nearest existing pale teal) |
| `sea_anemone_column` | `env_teal` | The sea anemone's column, base and oral disc, on the gelatinous surface (M28.18) |
| `sea_anemone_tentacle` | `flora_sage` | The sea anemone's tentacles, on the gelatinous surface (M28.18) |
| `seaweed_frond` | `flora_deep` | The seaweed clump's strap fronds |
| `seaweed_bladder` | `flora_sage` | The seaweed clump's bladders |
| `seaweed_stipe` | `stipe_brown` | The seaweed clump's holdfast and stipes (the darkest existing umber) |
| `kelp_olive` | `kelp_olive` | The giant kelp's stipes and part of its blades. `kelp_olive` is a new olive paint swatch |
| `kelp_gold` | `kelp_gold` | The giant kelp's golden-brown blades and bladders. `kelp_gold` is a new golden-brown paint swatch |
| `creature_shell` | `creature_rust` | The crab's carapace and walking legs. `creature_rust` is a new muted rust-brown paint swatch |
| `creature_bone` | `creature_bone` | The crab's claws, underside and eye stalks. `creature_bone` is a new bone paint swatch. Decision #371 (roles for organics) is closed: see "Organic roles and families" |
| `creature_isopod_shell` | `creature_lilac` | The giant isopod's plates, legs, antennae and tail fan. `creature_lilac` is a new pale lilac-grey paint swatch: nothing existing fits (the nearest, `infra_concrete_dark`, is a dull neutral grey) |
| `creature_isopod_eye` | `organic_black` | The giant isopod's eyes |
| `crab_carapace`, `crab_leg`, `crab_claw` | `creature_rust` / `creature_bone` (pattern: the other) | The crab (M28.14): smooth-shaded carapace, crisp legs, claws, underside, collars and eye stalks. Family `shell`, speckle and worn-edge masks. The legacy `creature_shell` and `creature_bone` roles stay as they were |
| `hermit_shell`, `hermit_body` | `creature_bone`, `creature_rust` | The hermit crab's borrowed shell, and its body, legs and claws. Family `shell`. Eyes keep `octopus_eye` (documented exception) |
| `yeti_crab_shell`, `yeti_crab_bristle` | `fish_white` (pattern `polyp_cream`), `creature_bone` (pattern `coral_tan`) | The yeti crab's carapace, abdomen and legs (`shell`); its arms, claws and bristles (`fibrous`) |
| `giant_isopod_shell` | `creature_lilac` (pattern `creature_bone`) | The giant isopod's plates, legs and antennae. Family `shell`. Eyes keep `creature_isopod_eye` (documented exception). The legacy `creature_isopod_shell` stays |
| `mussel_shell`, `mussel_old`, `mussel_interior`, `mussel_rock` | `mussel_shell`, `organic_umber`, `polyp_cream`, `floor_rock_black` | The vent mussel bed's live and old valves, valve interiors (`shell`) and the rock (`porous`) |
| `organic_jelly_bell` | `life_violet` | The cauliflower jelly's purple-blue bell (nothing organic was blue-violet; an existing swatch, no new paint) |
| `squid_skin` | `squid_rose`, pattern `nettle_maroon` | The squid's pale reddish mantle, head, arms and tentacle stalks; `smooth_skin` family, chromatophore speckle from the mask (M28.13) |
| `squid_fin` | `life_coral` | The squid's fins and tentacle clubs (an existing swatch, no new paint) |
| `seagrass_sand` | `floor_sand` | The seagrass patch's thin sand base pad (an existing swatch, no new paint) |

**Open-water and deep-sea fish** (M28.12, #1768; each asset has its own roles over the shared swatches and a family surface from `assets/palette/textures/<surface>/`. Where the asset is far from the family's size the surface is the asset's own copy with the same textures and its own tiling: `lanternfish_scales`, `lanternfish_spotted_glow`, `sailfish_scales`, `anglerfish_smooth_skin`, `anglerfish_spotted_glow`)

| Roles | Family | For |
| --- | --- | --- |
| `lanternfish_body` | scales (tail-ward), `fish_silver` countershaded to `fish_slate` by a gradient | Lanternfish body |
| `lanternfish_photophore`, `anglerfish_lure` | spotted glow, glow `light_photophore` | Light spots; the anglerfish lure bulb |
| `sailfish_back`, `sailfish_belly` | scales (tail-ward) | Sailfish back (fading to silver) and belly |
| `shark_back`, `shark_belly`, `stingray_back`, `stingray_belly`, `anglerfish_body`, `anglerfish_cavity` | smooth skin | Shark, stingray and anglerfish skin |
| `*_fin`, `sailfish_sail`, `shark_tail_edge`, `stingray_barb`, `anglerfish_tooth` | smooth skin | Fins, sail, tail edge, barb, teeth |
| `lanternfish_eye`, `lanternfish_pupil`, `sailfish_eye`, `shark_eye`, `stingray_eye`, `anglerfish_eye` | none: glossy | Eyes (documented exception) |

**Life**

| Role | Swatches | For |
| --- | --- | --- |
| `octopus_skin` | `octopus_umber`, pattern `organic_umber` | Octopus mantle and arm skin; `smooth_skin` family, soft mottling from the mask (M28.13) |
| `octopus_sucker` | `sucker_cream` | Octopus arm suckers |
| `octopus_spot` | `octopus_teal` | Octopus small flat teal spots on mantle and arms |
| `octopus_eye` | `organic_black` | Octopus pupil slits (no family: the documented exception for eyes) |
| `moray_skin` | `kelp_olive`, pattern `kelp_gold` | The moray eel's body and head; `smooth_skin`, mottled (M28.13) |
| `moray_mottle` | `kelp_gold` | The moray's blotches; `smooth_skin` |
| `moray_fin` | `organic_umber` | The moray's ribbon fin; `smooth_skin` |
| `moray_mouth` | `floor_rock_black` | The moray's mouth wedge; `smooth_skin` |
| `moray_tooth` | `creature_bone` | The moray's teeth; `shell` |
| `moray_eye` | `organic_black` | The moray's eyes (no family) |
| `turtle_skin` | `kelp_olive`, pattern `stipe_brown` | The sea turtle's head, flippers and scute ribs; `smooth_skin` (M28.13) |
| `turtle_shell` | `kelp_gold`, pattern `stipe_brown` | The sea turtle's carapace; `shell` family with a worn-edge speckle |
| `turtle_plastron` | `creature_bone` | The sea turtle's underside; `shell` |
| `turtle_eye` | `organic_black` | The sea turtle's eyes (no family) |

Environment, sea floor, life and flora have swatches but, apart from the roles above, no roles yet: those assets come from the image-to-3D route
with vertex colours. Moving them onto the palette is part of the migration (M13).

### Textured roles

A role whose `.tres` is a `TexturedRoleMaterial` (`src/palette/textured_role_material.gd`, a `ShaderMaterial`) takes its colour from a swatch like any [interior role](#roles) and adds the greyscale detail, normal and roughness maps from `assets/palette/textures/<surface>/` (made by `tools/interior_textures`). `src/palette/shaders/textured_role.gdshader` projects them triplanar in **world** space at the role's `grain_scale` (metres per repeat), so meshes need no UVs. `wear` (0..1, per role) blends every map toward the worn variant (polished, smoother, shinier); it is the fallback for meshes without a baked wear weight (see [Wear](#wear)). Glow, opacity and palette changes behave as in `RoleMaterial`; the colour never lives in the shader or the textures, and the information cyan stays reserved. Cost: **at most 12 texture samples per fragment** (#2042). Only the two strongest of the three triplanar planes are sampled, with the weights renormalised (the third carries the least). `TexturedRoleMaterial` picks a shader permutation: a role whose wear is uniform (`baked_wear` false and `edge_wear` 0: `interior_dark`, `interior_panel`, `trim_black`, `upholstery`) reads **one** map set, 2 planes x 3 maps = 6 samples, and the worn maps are never sampled (the set nearest its `wear` is bound: base below 0.5, worn from 0.5); a role whose meshes carry a baked weight or that uses the crease term (`baked_wear` true on `deck`, `hull_metal`, `control_interface`) blends both sets, 2 x 3 x 2 = 12. `TexturedRoleMaterial.sample_count()` reports the number and `test_palette_textured.gd` pins it below 18. Measure with `xvfb-run -a $GODOT --path . res://tests/frame_cost.tscn -- [--interior-only]` (plain vs the pre-#2042 shader vs current, in the pilot and sonar views); on llvmpipe the world and lighting dominate and the three modes were within noise, so the GPU figure is a playtest question.

`RoleMaterial.lookup(role)` and the post-import script return the textured material for such a role, so code that reads a role's swatch asks `lookup(role).get(&"swatch")` and does not cast to `RoleMaterial`. Seven roles are textured: `hull_metal` (`hull_plate`), `interior_panel` (`matte_panel`), `deck` (`tread_plate`), `control_interface` (`orange_paint`), and the three that share the **default metal**, `interior_dark`, `upholstery` and `trim_black` (`default_metal`, #2043). **Default metal.** The seats, the sonar bezel and the trim used to read as gravel (`dark_paint`, `vinyl` and `powder_coat` are pitted). `default_metal` is one calm set for the dark interior roles: low relief (detail amplitude and normal strength 1.8, both under `matte_panel`'s), mostly smooth, with a low base roughness (0.4 against `matte_panel`'s 0.82) and a glossier worn variant (the same worn roughness as every set, 0.2). Only `hull_metal`, `deck`, `control_interface` and `interior_panel` keep a pitted map of their own (`test_palette_textured.gd` pins this). Knobs: the swatch is unchanged, `grain_scale` and `wear` per role as above (`wear` toward 1 reads the glossy worn maps; a `.tres` change only), and the generator's `NORMAL_STRENGTH`, `BASE_ROUGHNESS` and the `default_metal` relief in `_intact_height` for the maps themselves. The old `dark_paint`, `vinyl` and `powder_coat` sets stay generated; `assets/palette/looks/dark_paint.tres` still uses `dark_paint`.

Uniform wear is highest on `control_interface` (0.4) as the most handled; `upholstery` and `trim_black` repeat every 0.5 m, the rest every metre.


### Masked roles

A model that arrives with painted colour (an image-to-3D mesh; the Tripo trial, #2272, #2276) can still take its look
from roles. Its painted texture is split into **masks**, one per material class, and a `MaskedRoleMaterial`
(`src/palette/masked_role_material.gd`, a `ShaderMaterial` on `src/palette/shaders/masked_role.gdshader`) names a role
for each class. `roles[0]` is the base, drawn wherever the masks are empty; 1 to 3 read `mask_a`'s red, green and blue;
4 to 6 read `mask_b`'s.

The classes mean the same thing on **every** masked asset, the **standard class order** (`MaskedRoleMaterial.Class`),
so masks, role lists and a wear profile's gains line up between assets:

| Class | Mask | Name | What it is |
| --- | --- | --- | --- |
| 0 | (uncovered) | `BASE` | the main painted surface |
| 1 | `mask_a` red | `SOFT` | rubber, fabric, hoses, joint gaiters |
| 2 | `mask_a` green | `ACCENT` | the second paint colour |
| 3 | `mask_a` blue | `IDENTITY` | the part that tells instances apart (a crew band) |
| 4 | `mask_b` red | `MARKING` | numbers, labels, stencils |
| 5 | `mask_b` green | `GLASS` | visors, lenses, dark screens |
| 6 | `mask_b` blue | `LAMP` | lamps and other glowing parts |

A model without a class leaves that channel empty; its role entry is then unused. A model that needs a class the
order does not have is a reason to change the order for everyone (and the masks made so far), not to reuse a slot.

Each class takes its **swatch, roughness, metallic, specular and glow** from its role (any kind
of role; a role's opacity, stripe, textures and own wear settings are not used, and world roles get no water absorption here).
`baked_normal` is the tangent-space normal map baked from the high-poly source. The masks, the shader and the material
carry no colour, and the painted texture is not shipped.

**Wear** on a masked material follows the wear shader's rule and knobs (`wear_blend.gdshader`, "Wear" below). The
settings are shared: a **`WearProfile`** (`src/palette/wear_profile.gd`, files in `assets/materials/wear/`) holds the
worn surface and the knobs, and every masked material that wears that way points at it through `wear`. An edit to a
profile reaches each of those materials at once, in the editor and in the game. The first profile is
`painted_metal.tres` (paint wearing to `hull_metal`). A profile holds:

- `worn_role`: the **one surface a worn place blends toward** (its swatch and finish: bare metal under paint), so the
  worn colour is a palette swatch too. Empty turns wear off.
- `gains`: how much each class wears, in the standard order (0 for soft, glass and lamp; a class past the list wears
  fully). `painted_metal` has 1, 0, 1, 0.6, 0.5, 0, 0.
- `edge_lo`, `edge_hi`, `edge_strength`: where the baked edge map starts and ends wear.
- `base_wear` (a floor everywhere), `ao_protects` (occluded places wear less), `ao_darken` (how much the baked AO
  shades the colour), and an optional `breakup` texture with `breakup_scale` and `breakup_strength` (patchy wear).

What stays on the asset's own material is what belongs to the asset: two more baked maps in the same UVs, `edge_map`
(0 on open faces, 1 on outside edges and corners) and `ao_map` (1 open, 0 enclosed), and the `show_mask` debug view, which draws
the wear in grey. An asset that should wear differently points at a different profile. With no profile, or no worn
role in it, the wear is off and only the AO shading remains. Cost: 5 texture samples per fragment (two masks, normal,
AO, edges), 6 with a breakup texture.

A swatch edit reaches the model at once. A role's finish is read when the material loads, on a palette change and on
`apply()`; in the editor it is also checked every frame, so tuning a role in the Inspector shows live (a role material
does not announce a roughness edit). To give one instance a different role for a class, duplicate the material and
replace that entry of `roles`: `HardSuitTripo.set_crew_slot()` swaps the arm band's role this way.

The first user is the trial hard suit, `assets/models/equipment/hard_suit_tripo/` (demo:
`hard_suit_tripo_demo.tscn`, keys 1 to 4 switch the crew band; 5 and 6 play test motions on its rig, 0 returns to rest). Its classes are shell (`interior_panel`), rubber
(`trim_black`), orange (`crew_suit`), band (`crew_band_2`), marking (`label_plate`), visor (`screen_off`) and lamp
(`lamp_work`), wearing by the `painted_metal` profile: stand-in choices from the existing roles, for Tristan to change. How the masks are made:
[`tripo_route.md`](tripo_route.md).

### Wear

The interior is **worn, but well maintained** (concept #1678): paint is worn through to polished metal where hands and boots touch, and the worn metal is smoother and shinier than the paint around it. The wear **rule**:

- Wear sits on convex corners and edges, near controls (handles, levers, switches, the orange interaction frames, seat edges, hatch rims) and along the deck's walkways. Open faces stay mostly intact.
- **Never** rust, grime, corrosion or missing parts. Worn is only smoother and shinier: the worn maps carry no stain, and wear never changes the swatch, so a role's colour is the palette's alone and the information cyan is untouched. A light under stealth red stays as dim as before, since only roughness and the greyscale detail change.
- The amount differs by role: `control_interface` the most (`wear_gain` 1.0, edge term 0.5), `deck` full along walkways (1.0), `hull_metal` the least (0.5), the rest default to 1.0 with the edge term off.

How it is delivered (path B of #1686). `textured_role.gdshader` reads a **baked weight** from a mesh's `COLOR_0` where the mesh has one: weight in red, alpha 0 as the "baked" flag (an unbaked mesh reads opaque white), scaled by the role's `wear_gain`. Where `COLOR_0` is absent the role's uniform `wear` applies (`TexturedRoleMaterial.wear_at` states the rule). On top, a **shader-side edge term** raises the wear on creases of meshes with smooth normals, by `edge_wear`; flat-shaded generated meshes get their edge wear from the build script's bake or from a chamfer, not from it. No generated cadkit GLB is baked (the triangle cost, `docs/asset_process.md` 8.1); the baked weight is the hull's: `tools/build_sub_hull.py` writes it for the deck (the walkway down the centreline, 0.3 m either side at full wear, fading to the floor weight over 0.25 m), the step's ends, the bulkhead's margin round the hatch opening, the hatch frame and the dome rim; hull walls and tower carry the floor weight (0.05). It cuts the deck, step and bulkhead triangles along the few planes where the weight bends (about 5,400 triangles more than before).

## Organic roles and families

**Decision #371 (roles for organic assets), closed in M28.21 (#1777).** Organics use live roles: every organic surface is named for a role, and a swatch change reaches the asset with no rebuild. The old question was whether cleanup should snap colours into vertex colours; the cadkit route (one build script per asset, surfaces named after roles) made that snap obsolete.

`tests/unit/test_organic_materials.gd` walks all 47 organic assets and holds three rules:

- every surface has a role material;
- every role has a family surface (`assets/palette/textures/<surface>/`: scales, smooth_skin, shell, gelatinous, porous, fibrous, spotted_glow, spiny, or an asset's own copy of one);
- no role points at a sub, infrastructure or information swatch, as `swatch` or as `pattern`.

The exceptions are listed, with reasons, in the test: eyes and pupils (small flat shapes), the plain fin roles of the reef fish and herring (thin membranes), the seagrass sand pad (a base, not an organism), `trim_black` (the shared interior trim role, still used by the angelfish, blue tang, clownfish and herring for markings) and `glass` (clear glass over a bioluminescent body). The test fails if an exception stops being used, so the list stays honest. Organics carry their detail in surface materials (family textures and pattern masks), not in geometry or vertex colour.

## Swatch sheets

Every swatch and role on a board, against the darkest background colour, under five lights. "1x" lights the board as
evenly as one of today's cabin lights lights a surface 1.5 m away. Regenerate with `cadkit palette --sheets`.

| Light | Sheet |
| --- | --- |
| White, 2x | ![](images/palette/palette_white_2x.png) |
| White, 1x | ![](images/palette/palette_white_1x.png) |
| White, 0.4x | ![](images/palette/palette_white_0.4x.png) |
| White, 0.15x | ![](images/palette/palette_white_0.15x.png) |
| Stealth red, 1x | ![](images/palette/palette_stealth_red_1x.png) |

## No colour literals in code

`tests/unit/test_no_colour_literals.gd` scans `src/` and fails on `Color(<number or string>)`, `Color8(...)`,
`Color.from_*` and any named colour other than `Color.WHITE`, `Color.BLACK` and `Color.TRANSPARENT` (neutrals). Wrapping
a swatch is fine: `Color(Palette.main().color(&"light_alarm"), 0.6)`. Allowed to hold values: `src/palette/`,
`src/debug/`, `src/lab/` and `src/ui/reticle.gd`. A single line can opt out with a `# palette-ok: <reason>` comment;
use it only for colours that are generated, not chosen (for example a hue per peer id).

## Still to move onto the palette

- The game's hard-coded colours: the world, creatures and objectives are done (M13.6); still to go are the gauges,
  the chart screen, the holographic maps and the debug overlay.
- The image-to-3D route's vertex-colour palettes (creatures, terrain).

## Surfaces (world roles)

A `WorldRoleMaterial` may point at a `RoleSurface` (`src/palette/role_surface.gd`): greyscale detail (multiplies the albedo), normal and roughness textures, tiling in metres per repeat and a strength for each; many roles share one. `src/palette/shaders/world_role.gdshader` samples it triplanar in rest-pose space (`UV` = x, y and `UV2.x` = z, falling back to object space when a mesh has none), normals blended by whiteout, no tangents. A role without a surface sets no surface parameters and skips the block. A surfaced role adds 9 texture samples (3 maps x 3 planes). The surface's mask texture feeds `pattern` (below). `TestSurface` generates the one test surface.

### Pattern

A surface's `orientation` (`NONE`, or ±X, ±Y, ±Z in rest-pose space) makes the directional pattern run along an axis: on each projection plane the shader rotates the maps' coordinates (and the normal map's slopes) so the texture's +V follows the axis projected onto that plane, for the detail, normal, roughness and mask alike. No extra samples. `NONE` projects as before; a plane the axis is perpendicular to is left unrotated.

A role's `pattern` names a second swatch. A mask value in 0..1 blends the role's `swatch` toward it, after the stripe and before absorption, so colour still comes only from swatches and a swatch edit reaches the pattern. `mask_mode` picks the mask: `TEXTURE` (the surface's `mask`, triplanar in rest-pose space, 3 samples), `GRADIENT` (a smoothstep along `gradient_axis` in rest-pose metres, with `gradient_offset` and `gradient_softness`; no samples, so countershading needs no surface) or `PRODUCT` (both multiplied). `pattern_contrast` and `pattern_threshold` shape the mask: `clamp((mask - threshold) * contrast + 0.5, 0, 1)`; low contrast is soft mottling, high is hard spots. A texture mode with no surface mask turns the pattern off. A role without `pattern` sets no pattern parameters. Cost: a pattern adds at most 3 samples (one mask), so surface plus pattern is 12 per fragment; each further mask would add 3.

The herring swim demo (`tests/herring_swim_demo.tscn`) shows the pattern sticking to a skinned body: press `T` (or set `test_surface`) to swap the body between its role and a `TestSurface` material with a dot-mask pattern. `tests/herring_swim_shot.tscn -- out.png pair` renders it at two swim phases; `tests/unit/test_herring_surface_demo.gd` checks that a marked vertex's pattern coordinate (its rest position) is unchanged while its skinned position follows the bones.
