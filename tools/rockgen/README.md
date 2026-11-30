# rockgen

Seeded rock generator for terrain dressing (arc #1257, concept #1177). `uv run rockgen.py <gravel|cobbles|boulders|outcrops> --variant N --seed S -o out.glb`, or `--library <dir>` for every class. Tests: `uv run pytest`. Class sizes, budgets and burial offsets live in `profiles.py`. Generated GLBs are never hand-edited.
Vent shapes (arc #1304, concept #1178): `chimney.py` makes active/dead chimneys and mounds; `uv run chimney.py --library` rebuilds `assets/decorations/vents` and `chimney_manifest.json`; `chimney_sheet.py` makes the review sheet.
