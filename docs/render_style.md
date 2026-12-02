# Render style: dim, specular, smooth

How Silent Water's 3D image should look in light and surface: the rendered look the engine aims for. [`art_direction.md`](art_direction.md) says *what* things look like (brutalist concrete, the modern sub, soft neon). [`palette.md`](palette.md) says which colours they are. This file says *how the image is rendered*. Decided by Tristan on 2026-12-02 (#2073).

The reference images are in [`assets/media/render_style/`](../assets/media/render_style/): the scout sub's exterior in five lighting treatments, beside the plain version they came from. Tristan's verdict: **"the textures and lighting are perfect as they are"**. The tilt-shift in them is **"borderline too strong, but probably just this side of it"**, so treat the art as the upper limit for that effect.

The style was drawn from frames of the Dawn of War games, studied for presentation only, never for subject: no gothic shapes, skulls, gears or armour come with it. Those frames aren't committed because they're game screenshots; this file describes what was taken from them.

## In one line

**Smooth, satin-glossy surfaces that catch crisp highlights, in dim, hazy light with deep shadows and a few small glowing accents, presented like a beautifully painted miniature.**

## Surfaces

- **Smooth and readable.** Large clean panels and simple masses. Detail comes from shape, panel seams and wear on edges, never from fine noise, grain or busy micro-texture. A surface should read at a glance from across the water.
- **Satin to glossy coatings.** Painted and powder-coated metal is satin, not chalky. It has a visible sheen, and a moving light slides across it. Bare or polished metal is glossier. Glass and acrylic (the dome, lenses, screens) is near-mirror and carries strong reflections.
- **Highlights define form.** In the dark, a shape is read mostly by its specular highlights: thin bright lines along edges and rims, and soft streaks across the curve of rounded plates. Chamfered edges (cadkit's rule) are what catch them, so keep chamfers in the geometry and let wear lighten them slightly.
- **Wear is fine and edge-led.** Light scuffs and worn paint on edges and where hands and feet go, as `art_direction.md` already says. Wear brightens edges a little and never dirties whole surfaces.
- **Colour stays the palette's.** One dominant colour per object (the sub's grey, the orange bands), richly saturated rather than washed out, with dulled metal and one accent colour. Textures stay greyscale pattern and relief, so swatches still carry all colour (#1153).

## Light

- **Dim overall, with deep shadows.** Ambient light is low and shadows stay dark: they aren't lifted to show detail. This fits the water's absorption model (`palette.md`, "World roles absorb"): the sun fades with depth, and at depth the image is built from the sub's own lights and the world's practical lights.
- **One key light, often as a rim.** Where there is sunlight or a strong lamp, it reads best from above or behind, skimming the hull and outlining it. A soft fill is allowed, but never so strong that it flattens the highlights.
- **Practical lights as accents:**
  - the sub's white LED work lights cutting short beams;
  - amber and red neon on the architecture;
  - cyan screens and instruments seen through glass;
  - small glowing lenses and indicator lamps.

  They are small, bright and few, with a soft glow around them. They follow the palette's rules: amber, yellow and red on infrastructure; cyan for information only; white or stealth red for the sub.
- **Warm against cool.** Cool blue-green water light against warm amber practicals gives the split warm-and-cool look of the references (`style_2_amber_haze.png`, `style_4_cinematic.png`).

## Atmosphere

- **Haze gives depth.** Volumetric fog separates the subject from the background and gives light beams shape and short reach. Distant forms fade to soft silhouettes.
- **Particles catch the light.** Marine snow and silt show where light passes through them, as the design doc already describes. In the references they're what makes the water feel thick.

## Presentation: the miniature look

- **Shallow depth of field.** The subject is sharp, and the near foreground and the far background soften. Exterior and cinematic views use it most.
- **Tilt-shift, mild.** A narrow sharp band through the subject, blurring toward the top and bottom of the frame. Together with high camera angles and rich colour, it makes things read like painted scale models (`style_1_tilt_shift_teal.png`, `style_5_top_down_miniature.png`). **Keep it at or below the strength in the reference art.**
- **This isn't a fuzzy filter.** The design doc rules out "grain, static, dither or fuzzy filters". Depth of field and tilt-shift are optical effects around a sharp subject, not a filter over the whole image, and the subject is always crisp.
- **Where it applies is still open (#2073):** possibly everywhere, or only exterior views, the map table's hologram and cinematic shots. In first person, inside the sub, the effect would be subtle depth of field at most, so it never blurs what the player needs to read.

## In Godot

These are starting points, to be tuned against the reference images in play. None needs anything exotic.

| Look | How |
| --- | --- |
| Satin and glossy surfaces | Lower **roughness** on painted metal (about 0.3 to 0.5), bare metal lower still, glass and acrylic near 0.05. Role roughness today is mostly 0.6 to 0.95, which is rougher than this style; retuning it is follow-up work. World roles already use the GGX specular model. |
| Highlights from geometry | Keep cadkit's chamfers. Edge wear (M13.14) lightens edges a little. |
| Reflections on glossy and glass surfaces | Screen-space reflections, plus reflection probes where a space is enclosed (the cockpit dome, the cabin). |
| Dim light with deep shadows | Low ambient (the environment's `ambient_light_energy` is 0.15 today; world roles replace ambient with the preset's absorbed ambient), with shadows on the key and practical lights. SSAO for contact shadows. |
| Practical glow | The environment's **glow** is already on (HDR threshold 0.9). Emissive roles and lamps should sit just above the threshold so they bloom softly, not flare. |
| Haze and beams | **Volumetric fog** (Forward+), already part of the plan. |
| Tone | The environment already uses a filmic tonemap (`tonemap_mode = 2`). Keep the curve that holds deep blacks and bright highlights together. |
| Depth of field | `CameraAttributesPractical` far and near blur on exterior and cinematic cameras. |
| Tilt-shift | A small full-screen shader that blurs by distance from a horizontal focus band on screen (not by depth), with a strength cap matching the reference art. It applies only to the views chosen for it. |

## References

| File | Treatment |
| --- | --- |
| `base_scout_plain.png` | The plain exterior the treatments were made from (2.1 exploration art) |
| `style_1_tilt_shift_teal.png` | High camera, strong tilt-shift, cool teal haze, glossy highlights, cyan glow in the dome |
| `style_2_amber_haze.png` | Amber lamps of a concrete structure fill the water with golden haze; warm rim light, cool shadow below |
| `style_3_low_key.png` | Near-black water; the sub defined by specular edges, short LED beams and cyan-lit crew |
| `style_4_cinematic.png` | Eye-level, shallow depth of field, cool light from above and warm from below, light shafts |
| `style_5_top_down_miniature.png` | Steep overhead view, tilt-shift, the sub's lights pooling on dark rock: a tabletop miniature under a lamp |

All six are Nano Banana 2.1 images, so they're exploration art. They show the target look, not exact geometry.
