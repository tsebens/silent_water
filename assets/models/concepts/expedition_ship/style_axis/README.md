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

**Pick (Tristan):** the mezzanine ring (b): depth, and the sub present and centred.

## Round 3 (2026-12-14): the mezzanine ring, one layout from four cameras

Layout (`round3/round3.py`): the sub points fore, as the ship does. The gallery rings the hall and is deeper at the
fore end, a platform with the pin map table in its middle and the sub maintenance terminal at its railing, facing
the sub. The science lab is on the mezzanine, aft of the sub. Lower floor: the moon pool, dive-suit lockers under the
side galleries, and the contract terminal fore of the sub, under the fore platform. More wear, slightly more conduit.

Shot 3 used round 2's `b` as a style reference. With the reference, shots 1, 2 and 4 copied its camera and ignored
the layout (kept in `round3/rejected/`), so they were re-made text-only (`NOREF=1`), with the style written out.
Text-only follows the layout but over-shoots the wear in places.

**Pick (Tristan):** the aft-gallery view (shot 1) looks best: the map table up near the far wall with a large display
over it. The map-table view (shot 2) has the sub maintenance terminal and the aft lab right, and its colour is
wanted more widely: restrained, but enough to give texture and depth to otherwise monochrome steel.

## Round 4 (2026-12-14): one hero view

`round4/round4.py` repaints round 3's shot 1 (camera and architecture kept) with shot 2 as a second reference: the
maintenance terminal at the fore railing facing the sub, shot 2's warm painted frames, banded conduit and amber
lights, and a little less grime. Three variants; the sub kept shot 1's battered look in all three.

**Reopened (Tristan, 2026-12-14):** the locked hero still feels too dingy, dark and cave-like. The ship is home base:
it should feel pleasant and appealing, distinct from the dark, oppressive dives.

## Round 5 (2026-12-14): home base

`round5/round5.py` repaints round 4's `hero_v3` (camera and architecture kept) five ways: `a_cleaner` (less wear,
more light), `b_warm_lit` (bright warm evening-hangar light, off-white panels), `c_colourful` (several functional
hues: yellow railings, teal-green lockers, oxide-red safety points, slate-blue gantry), `d_homely` (signs of a crew
living here: coffee station, rug, plants, jackets, framed pictures) and `e_skylight` (a skylight strip with morning
daylight). The sub kept the reference's battered look in all five.

**Feedback (Tristan):** the skylight is liked a lot; move it off the gantry's line, to either side of the crane.
Round 5's colours are good; add green.

## Round 6 (2026-12-14): skylights beside the gantry, and green

`round6/round6.py` repaints round 5's `e_skylight` with `c_colourful` as a colour reference: two skylight strips
either side of the gantry, and four kinds of green: `a_green_paint` (sage lower panels, green-teal lockers),
`b_green_plants` (planters along the galleries), `c_green_both` (both, restrained) and `d_green_lead` (forest green
replaces orange on the structural frames). The skylights moved to the sides in `a` and `c` only; `b` and `d` kept
the central strip over the gantry.

**Pick (Tristan):** combine round 6's `c` (side skylights, plants) with `d`'s forest-green frames.

## Round 7 (2026-12-14): the combination

`round7/round7.py` repaints round 6's `c_green_both` with `d_green_lead` as the colour reference: forest-green
frames and gallery fascias, orange kept to the sub and safety details. Three variants. `combo_v2` keeps the
gantry's ceiling solid with skylights only at the sides; `v1` and `v3` brought the central skylight back.

**Direction (Tristan):** round 7's `combo_v2` look (not yet locked). Now explore layouts: open plan with varied levels;
asymmetric, distinctive use of vertical and lateral space; the sub and the map table the two focal points, other
stations side dressing.

## Round 8 (2026-12-14): layouts, as cutaways

`round8/round8.py`, text-only, the round 7 look written out, one isometric cutaway per layout:
`a`/`b` the map table on a platform over the science lab, stairs either side, joined to a mezzanine, pool aft (`a`)
or fore (`b`); `c`/`d` the map table in a shallow pit at the centre, pool fore (`c`) or aft (`d`); `e` asymmetric
terraces; `f` asymmetric split level. The cutaways came out illustrated rather than painterly, which suits reading a
layout; `e` and `f` follow their briefs loosely.

**Pick (Tristan):** round 8's `e`, the asymmetric terraces: nonsensical from one standpoint, but distinct, novel and
quick to internalize. The pit is liked too, but less; ways to combine them were invited.

## Round 9 (2026-12-14): terraces, and the pit folded in

`round9/round9.py` edits round 8's `e` (camera and style kept): `a_amphitheatre` (the terraces become broad seating
steps descending to the map table in a pit at their foot, open toward the sub), `b_balcony_pit` (the table recessed
into its mid-level terrace; the dish barely reads), `c_pit_under_terraces` (the table in a pit on the lower floor
between the pool and the terraces) and `d_eye_level` (`e` unchanged, from the floor beside the pool). The wear in
these follows round 8's `e`, heavier than the round 7 look.
