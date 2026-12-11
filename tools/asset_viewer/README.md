# Asset viewer

Packs a generated asset into one HTML page with a 3D viewer, so a model can be turned and inspected outside Godot (in a
browser, or published as a claude.ai artifact from a session).

```
uv run --project tools/cadkit python tools/asset_viewer/pack.py assets/models/facility_parts/docking_collar out/docking_collar.html --title "Docking collar"
```

- It embeds every GLB in the folder (`--only a.glb,b.glb` to choose) and, for a baked part, its
  `<stem>_{normal,ao,edges}.png` maps at 1024 px.
- Views: the worn look, plain role colours with no maps, the edge mask, occlusion, baked normals; a wireframe; a
  turntable.
- The mesh, UVs and baked maps are the game's own. The shading is three.js: surfaces take their palette role's swatch,
  and roles with a worn look in the game get an approximation of it from the edge mask. Read it for form, edges and
  where wear falls, not for final colour; the Godot sheets (`cadkit sheet`) stay the reference for the look.
- A scene whose parts are laid out by a script at runtime (the ladder) shows its parts at their own origins, not
  assembled.
- The page loads three.js r128 from cdnjs and jsDelivr, so it needs a network connection to open.
