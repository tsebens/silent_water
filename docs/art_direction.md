# Art direction

How Silent Water should look. The design doc's *Visual direction* section is the summary; this file is the detail, and the reference for anyone making assets. Update both when the direction changes.

## In one line

**Brutalist concrete and steel, lit by soft fading neon, alone in a vast dark ocean.**

## Feel first

Everything Raindrop built must feel **industrial, utilitarian and competent**. That feel matters more than any specific detail. Rivets, bolts and labels are tools for getting there, not requirements.

The genre's usual look is sleek, rounded and cyberpunk, and most of the early mood board shares it. Borrow that look's lighting and polish, but not its smooth consumer-product shapes.

## Architecture: brutalism under pressure

Raindrop's infrastructure follows brutalist construction: massive, honest, built to outlast the people who built it.

- **Materials:** smooth, angular concrete and steel. Board-marked or poured concrete, steel railings, trusses and frames. Little ornament; structure is the decoration.
- **Massing:**
  - heavy horizontal slabs stacked and stepped outward, with cantilevered tiers wider than their base
  - deep overhangs with coffered or ribbed undersides
  - repeated vertical fins and ribs
- **Support:** thick columns and splayed, angled struts that make the load path visible. Buildings lifted off the ground on pilotis or legs.
- **Openings:** long ribbon windows or slots set deep in the mass, never large glass domes. Glass is a small, recessed exception in a wall of concrete.
- **Repetition and modularity:** identical bays, modules and ribs repeated along a structure. This reads as engineered and makes buildings easy to build from parts.
- **Contrast with nature:** architecture is hard-edged, flat-faced and angular, while the terrain is soft, sloping and organic. A station should never be mistaken for rock, even as a silhouette.

## Light: soft fading neon

The colours themselves, and the rules for using them, are in [`palette.md`](palette.md). Name colours by palette
swatch or role, never by value.

- **Colors:** soft neon in **amber, yellow and red**. Use them as lines, strips, slots and small point lights on the architecture, not as floodlighting. Blue and green are out: they vanish against the water and would compete with the cyan of readouts and with sea life.
- **Soft, not cyberpunk:** low intensity, wide glow, no hard magenta-and-cyan signage. Light should seem to come from the structure, through its slots and windows and along its edges.
- **Fading reach:** colored light falls off quickly into the fog. A station is a few glowing lines and windows hanging in the dark, which shows how vast the ocean is and how isolated the infrastructure is.
- **The ocean around it stays dark:** deep teal to black, marine snow, volumetric beams with short reach.
- **Infrastructure reads light against the dark:** its concrete and metal are painted lighter than they would be in reality.
- **White and red light remain gameplay** (see the design doc). The sub's working lights are halogen white or a dim, rusty stealth red; the bright red is for alarms only.
- **Sea life is bright and cool, near neon** (violet, magenta, coral, jade, peach), and flora adds muted greens and pale yellow. Neither uses the bright cyan reserved for information.

## Render style

How the image is rendered (light and surface, as distinct from what things are) is in [`render_style.md`](render_style.md), decided on 2026-12-02 (#2073). In short:
- smooth, satin-glossy surfaces that catch crisp highlights;
- dim, hazy light with deep shadows;
- a few small glowing practical lights as accents;
- a mild miniature or tilt-shift presentation.

References are in `assets/media/render_style/`.

## The sub

The sub is a different object from the stations. Per M7 it's a **modern, utilitarian near-future research sub**:
- satin, muted surfaces: a powder coat with a soft sheen that catches highlights, not chalky ([`render_style.md`](render_style.md))
- backlit gauges
- hidden cove lighting at the top of the walls, with occasional point sources
- holographic map displays
- a glass dome over the pilot

**Modern, not antiquated.** The sub is reliable because it is overbuilt and well kept, not because it is old. Its
look is today's heavy equipment and workboats: an excavator cab, a crane pendant, a research submersible, a modern
wheelhouse. Concept art and models should avoid the WW2 submarine look that the genre drifts toward.

| Use | Avoid |
| --- | --- |
| Welded and bolted steel and aluminium, satin powder-coated grey with safety-orange accents | Riveted plates, brass, bare rust |
| Guarded toggles, rocker switches and rotary selectors in clean modern panel layouts, LED indicator lamps | Rows of antique dials in brass bezels, valve hand-wheels as decoration |
| Engraved label plates (shapes only, no legible text) | Stencilled lettering |
| Braided cable looms, modern connectors, hex bolts | Cloth-wrapped wiring, exposed bare pipework as the main texture |
| Cove lighting, backlit modern gauge faces, LED work lights | Caged incandescent bulkhead lamps everywhere |

Structure can still show (frames, ribs, conduit), but it is machined and welded, not riveted. Wear is scuffs, worn
paint on edges and walkways, and scratched plastic, never corrosion.

Its hull is generated from `assets/models/vehicles/sub_interior/program.yaml` by `tools/build_sub_hull.py`, so the hull shape is set there, not here.

The sub and the stations still share one feel: industrial, utilitarian, competent. The sub is the crew's well-kept working tool; the stations are the massive, aging network it serves. Brutalist massing belongs to the stations, not the sub.

### Interior metal

Interior surfaces (hull shell, deck, hatch and fittings) share one procedural material, `src/sub/worn_metal.gdshader`, assigned per part by `SubModel`. It is matte industrial metal: low-contrast panel seams, light scratches, and edge and walkway wear. It is crisp, with no grain or noise filter, and it supports the silhouette rather than competing with it. Glass and displays keep their own looks; the exterior is untouched.

| Parameter | Default | Meaning |
| --- | --- | --- |
| `base_tone` | per part (shell `0.15,0.17,0.18`, fittings `0.24,0.27,0.29`) | Base colour |
| `wear_amount` | 0.35 | 0 pristine to 1 heavily worn (scratches, seam edges, walkway) |
| `scale` | 1.0 | Pattern density; panels are 1 m / scale |
| `metallic_amount`, `roughness_amount` | per part | Surface response |
| `walkway_height` | 0.35 | Local height (m) below which floor wear builds up |

## The expedition ship

The operational deck's concept is locked in `assets/models/concepts/expedition_ship/deck/concept/` (Tristan,
2026-12-14, #2453). The deck is **home base**: bright, calm, pleasant and appealing, deliberately distinct from the
dark, oppressive dives, while still a competent working ship.

- **Light:** daylight through skylights in the sloped ceiling panels, mixed with warm-white interior light. Light
  wear only; never dingy or cave-like.
- **Colour adds texture.** Cream and off-white panels between forest-green structural ribs; signal-yellow railings,
  green-teal lockers, oxide-red safety points, a slate-blue gantry, colour-banded conduit, a few plants. Use
  **several distinct hues, not only orange** (Tristan, 2026-12-14); orange stays on the sub and safety details.
  Cyan stays reserved for information.
- **Layout:** open plan, asymmetric, with varied levels; the sub and the map table are the two focal points.

## Props and equipment

Props inside the sub follow the sub. They're compact and purposeful, matching its satin finish and lighting, with heavy-duty modular parts and a clear function at a glance.

Equipment that belongs to the network, such as sensor arrays, cable junctions, buoys and station hardware, follows the architecture: angular, slab-like, overbuilt.

Everything is worn by age and pressure, never sloppy.

## References

Kept in `assets/media/architecture/`:

| File | Reference | What to take from it |
| --- | --- | --- |
| `geisel_library.png` | Geisel Library, UC San Diego (William Pereira) | Stepped, cantilevered concrete tiers on splayed angled struts; ribbon glazing set deep in the mass |
| `barbican_estate.png` | Barbican Estate, London | Long repeated concrete balconies on heavy pilotis; massive horizontal bands; structure meeting water |
| `national_theatre.webp` | National Theatre, London (Denys Lasdun) | Board-marked concrete; stacked horizontal terraces with coffered soffits; tower blocks; simple steel handrails |
| `cantilever_on_cylinders.png` | A brutalist block cantilevered over cylindrical cores | One heavy slab lifted on drum-like cores and a few columns; a deep overhang with a ribbed soffit; a single row of deep vertical fins along one face; small punched openings |
| `hayward_gallery.webp` | Hayward Gallery, Southbank Centre, London | A ribbed box cantilevered over a single heavy column; a long letterbox window set deep in a projecting band; a row of pyramid rooflights along the top; louvred vents in a plain face |

Still to add: concept art from the film *Underwater* (2020), a heavy station on the seafloor with a truss tower and
small cool lights in near-total dark; and Patrik Rosander's monolithic ribbed seafloor modules, with tiny warm window
lights and fog swallowing distance.

The earlier mood board in `assets/media/` remains a reference for lighting, palette and underwater atmosphere. Where it shows sleek, rounded forms, this file takes precedence.

## Style bible

The asset pipeline's prompt blocks and class profiles live in `assets/style_bible/` (see its `README.md`). They are seeded from this file; when the direction changes here, update them too.
