# rockgen

Seeded rock generator for terrain dressing (arc #1257, concept #1177). `uv run rockgen.py <gravel|cobbles|boulders|outcrops|monoliths> --variant N --seed S -o out.glb`, or `--library <dir>` for every class. Tests: `uv run pytest`. Class sizes, budgets and burial offsets live in `profiles.py`. Generated GLBs are never hand-edited.
Vent shapes (arc #1304, concept #1178): `chimney.py` makes active/dead chimneys and mounds; `uv run chimney.py --library` rebuilds `assets/decorations/vents` and `chimney_manifest.json`; `chimney_sheet.py` makes the review sheet.
Monoliths (arc #1648, concept #1641): 6 to 12 m rocks, flatter and broader than outcrops, buried 2 m, each with a convex `-convcol` hull. Meshes carry no UVs; the triplanar rock material projects from world position, so scale comes from the mesh's real metres and nothing needs unwrapping.
