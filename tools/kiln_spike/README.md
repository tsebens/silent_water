# Kiln spike: hard suit

An exploratory test of [kiln](https://github.com/instruktlabs/kiln) (`@instruktlabs/kiln`, MIT) as a route for
building assets from concept art. The subject is the hard suit
(`assets/models/concepts/equipment/hard_suit/concept/hard_suit_turnaround.png`). Nothing here is wired into the game
or the asset pipeline.

## What it does

A kiln program is JavaScript that builds a model from primitives. `hard_suit.template.js` is the suit with every key
dimension (about 75) in one block `P`; `gen_suit.py` fills that block from a fit file and writes `hard_suit.kiln.js`.
The dimensions are found by an optimiser, not by hand, against two references:

- **The art's outlines.** `art_masks.py` segments the three turnaround views; `suit_params.py` draws the same
  primitives as flat silhouettes, fast enough to fit against.
- **The Tripo model's volume.** The Tripo suit (PR #2286, `hard_suit_tripo.glb`) came down in 16 parts.
  `tripo_align.py` scales it to the art, `tripo_solid.py` fills the assembled suit with 1 cm voxels and gives every
  inside voxel to the nearest part, and `suit_vox.py` scores kiln volume against those territories, so the score does
  not depend on how either model is cut into parts.

`fit_combined.py` fits everything to both at once (under five minutes). `fit_suit.py` is the outline-only fit and
`fit_vox.py` a volume-only fit of chosen part groups. The fits run on fast stand-ins for the kiln geometry; every
reported number is then measured on the baked kiln model (`bake.sh`: `vox_score.py` for volume, `measure.py` for
outlines).

## Results (baked model)

| Volume shared with Tripo | Outline-only fit | Combined fit |
|---|---|---|
| Torso | 0.804 | 0.869 |
| Legs | 0.678 | 0.870 |
| Arms | 0.704 | 0.885 |
| Helmet | 0.875 | 0.896 |
| Pack | 0.822 | 0.871 |
| Pauldrons | 0.718 | 0.934 |
| Hands | 0.357 | 0.647 |
| Nozzles | 0.553 | 0.575 |
| Whole suit | 0.749 | 0.872 |

| Outline shared with art | Hand-placed (v3) | Outline-only fit | Combined fit |
|---|---|---|---|
| Front | 0.886 | 0.877 | 0.948 |
| Side | 0.804 | 0.937 | 0.937 |
| Back | 0.887 | 0.880 | 0.950 |

`results/` holds the fit files, the part scores and comparison sheets.

## Lessons

- An outline score needs a visual check every round. The first outline fit buried the visor and hid the nozzles while
  scoring well.
- Three flat views do not fix depth. The outline-only fit made the legs 162 L against Tripo's 137 L.
- Check the reference before trusting a disagreement. The first art masks had the gap between the legs filled in
  (the ground line closes it off), which merged the model's legs and looked like a conflict between the art and Tripo.
- Most Tripo parts are open shells. Capping each part's holes carves false hollows; filling the assembled suit works.
- Ellipsoids, cylinders and boxes top out near 0.87 to 0.93 per part. Hands and nozzles need shaped geometry.

## Running it

Kiln and its outputs are not committed. In this folder:

```bash
npm install --prefix /tmp/kiln @instruktlabs/kiln
```

then create a kiln workspace so `kiln.mjs` sits beside these files (see kiln's README), and put the Tripo GLB's
dumped parts at `out/tripo_parts.npz` (`blender -b -P dump_glb.py -- <glb> out/tripo_parts.npz`). Python steps that
need scipy run under the cadkit environment (`uv run --project ../cadkit python <script>`). Order: `art_masks.py`,
`tripo_align.py`, `tripo_solid.py`, a fit, then `source bake.sh; bake results/fit_combined.json <tag>`.

In the cloud container kiln's GPU renderer refuses the software adapter, so kiln's own views are flat-coloured;
`blender_glb.py` renders shaded views of the GLB.

`hard_suit_v1.kiln.js` and `hard_suit_v3.kiln.js` are the first hand-placed passes, kept for comparison.
