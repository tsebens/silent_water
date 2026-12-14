# Expedition ship deck: style axis (#2453, #2448)

Look-and-feel only, not layout. One scene brief, a style axis from heavy industrial / retro-analog (1) to sleek
near-future (5). References for the blend: *Underwater* (2020), *The Meg*.

## Round 1 (2026-12-14)

Nano Banana 2.1, called directly by `round1/style_axis.py` (prompts in `round1/prompts.json`) rather than through
`asset concept`, whose shared style anchors would pull every step toward one end of the axis. `contact_sheet.jpg`
shows all five. The submarine in the images is the image model's invention, not one of the game's hulls.

| Step | Image |
| --- | --- |
| 1 Industrial | `round1/1_industrial.jpg` |
| 2 Industrial-leaning | `round1/2_industrial_lean.jpg` |
| 3 Even blend | `round1/3_blend.jpg` |
| 4 Sleek-leaning | `round1/4_sleek_lean.jpg` |
| 5 Sleek | `round1/5_sleek.jpg` |

**Pick (Tristan):** step 4's architecture, a little more worn and aged without losing its shapes; the exposed conduit
and piping of step 2; step 1's solid 3D map relief as a possibility. Not rusty, no I-beams, not a spaceship or hospital.

## Round 2 (2026-12-14): layouts around step 4

`round2/round2.py` sends step 4 as a style reference with an aged, conduit-dressed style paragraph and one layout per
shot (`round2/prompts.json`). Layout only as inspiration; the sub is still the model's invention.

| Shot | Layout |
| --- | --- |
| `a_long_hall` | Long hall; gantry rails run to a module rack at the far end; map table on a raised platform |
| `b_mezzanine_ring` | Pool on the lower floor; map table and lab on a gallery overlooking it |
| `c_bridge_over_pool` | Pool in a stepped sunken well; a bridge at hatch height as the boarding and launch point |
| `d_module_wall` | Pool off-centre before a wall of racked module pods; map table as the room's centre |
| `e_windows_to_sea` | Windows along the outer wall onto the night sea |
| `f_pin_table` | Close-up: the map as a physical pin relief with projected cyan contours |
