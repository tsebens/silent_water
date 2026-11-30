# rockgen

Seeded rock generator for terrain dressing (arc #1257, concept #1177). `uv run rockgen.py <gravel|cobbles|boulders|outcrops> --variant N --seed S -o out.glb`, or `--library <dir>` for every class. Tests: `uv run pytest`. Class sizes, budgets and burial offsets live in `profiles.py`. Generated GLBs are never hand-edited.
