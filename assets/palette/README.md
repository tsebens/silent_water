# Palette: colours, roles, looks and the asset layout

How surfaces look in Silent Water. **Code** that computes a surface lives in `src/palette/`; **content** you tune lives
here, in `assets/palette/`. Colours and roles are described in [`docs/palette.md`](../../docs/palette.md).

## Layout

```
src/palette/                       code: how a surface is computed
  shaders/                           shared surface shaders (*.gdshader) and includes (*.gdshaderinc)
  *.gd                               material classes (RoleMaterial, TexturedRoleMaterial, ...)

assets/palette/                    content: what surfaces look like
  palette.tres                       colour swatches
  roles/                             one material per role
  shaders/                           the wear shaders every look is built on: wear_blend.gdshader (paint over
                                     metal, masks and normal baked per part: cadkit's baked route) and
                                     edge_wear_paint.gdshader (a coat over worn metal, one wear map per part: the
                                     sub's hull); and steel_wear.gdshader (paint, rust and silt on structural
                                     steel, sampled in metres: the plate_steel look)
  looks/                             parent looks on those shaders, shared by every asset group: painted_steel,
                                     orange_paint, dark_paint (wear_blend), bare_steel (painted_steel worn through
                                     everywhere: a MaterialInstance of it) and coat_grey, coat_ochre, coat_dark
                                     (edge_wear_paint, the sub's finishes), plate_steel (steel_wear, structural steel), and concrete_cast,
                                     concrete_cast_dark, concrete_panel (on assets/materials/shaders/
                                     concrete_wear.gdshader, for baked concrete structures). Named after the surface, never after
                                     an asset. An asset's material is a MaterialInstance of a look that adds only
                                     its own maps, so tuning a look changes every asset on it
  textures/<surface>/                shared tiling textures, one folder per surface:
                                     <surface>_albedo.png, _normal.png, _roughness.png. Downloaded CC0 sets
                                     (satin_coat, matte_coat, polished_steel: the coats and the worn metal) keep
                                     their source.json (origin and licence) and are .jpg. The generated concrete sets
                                     (concrete_<kind>: _albedo.jpg, _normal.png, _roughness.jpg, _height.jpg) are
                                     written by tools/kiln_spike/plant/concrete_gen.py
  lookdev/                           look-dev scenes for judging looks

assets/models/<group>/<slug>/      everything about one asset
  <slug>_<part>.glb, <slug>.tscn     the model and its scene
  component.yaml, brief.yaml         catalogue entry and brief
  maps/                              baked maps: <slug>_<part>_normal.png, _ao.png, _edges.png
  materials/                         the asset's materials: <slug>_<part>.tres (per role later: _<role>.tres)
  review/                            render sheets
```

The rule: **shared things live in the palette; things about one asset live in the asset's folder.** Shaders that
belong to one system (terrain, water, the hologram) stay with that system's code.

## Who owns what

- **Generated, by the pipeline:** models, scenes, baked maps (anything a build or bake writes). Never edited by hand;
  rebuilt by their script. Each map's `.import` is written with it, so a normal map imports as a normal map and a
  mask as lossless data.
- **Hand-owned, by Tristan:** `looks/`, `textures/`, and every asset's `materials/`. The pipeline creates a material
  once, then never overwrites it; agents change these only when asked.
- **Never committed:** high-poly meshes and bake intermediates, in the git-ignored `.asset_work/`, rebuilt from the
  build script.

## Conventions

- **Names** are snake_case. Every file of an asset starts with its slug (`capsule_wall_hatch_left_frame_edges.png`),
  so Godot's file search finds it directly.
- **Map names** are a fixed set: `normal` (tangent space, baked from the high-poly), `ao` (ambient occlusion),
  `edges` (convex edges, for wear). New kinds are added here first.
- **Texel density:** a baked map has about 1024 pixels per metre of its part's longest side, as a power of two from
  256 to 2048 (a 1.36 m hatch frame gets 2048). Assets then look equally sharp side by side.

## Today

`lookdev/capsule_wall_hatch/` is the first asset in this layout: the capsule wall hatch at about 20k triangles with its
baked maps and two materials on the shared wear shader (`src/palette/shaders/wear_blend.gdshader`). Rebuild it with
`tools/lookdev/make_hatch_lookdev.(sh|bat)`. Concept #2129 makes this the standard route for generated assets.
