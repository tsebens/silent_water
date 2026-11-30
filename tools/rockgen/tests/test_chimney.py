import json

import numpy as np
import pytest

import chimney
import chimney_sheet
import rockgen
from chimney import KINDS
from test_library import assert_glb_matches

MANIFEST = json.loads(chimney.DEFAULT_MANIFEST.read_text())
CASES = [(k, v) for k, kind in KINDS.items() for v in range(kind.variants)]
IDS = [f"{k}_{v}" for k, v in CASES]


def _bytes(vent, tmp_path, name="x.glb"):
    chimney.write_glb(vent.name, vent.visual, vent.pieces, tmp_path / name)
    return (tmp_path / name).read_bytes()


def _edges(tris):
    e = {(min(a, b), max(a, b)) for t in tris for a, b in ((t[0], t[1]), (t[1], t[2]), (t[2], t[0]))}
    return np.array(sorted(e))


@pytest.mark.parametrize("kind", sorted(KINDS))
def test_same_seed_is_byte_identical_and_seeds_differ(kind, tmp_path):
    a = _bytes(chimney.make_vent(kind, 2, 5), tmp_path, "a.glb")
    b = _bytes(chimney.make_vent(kind, 2, 5), tmp_path, "b.glb")
    assert a == b
    assert a != _bytes(chimney.make_vent(kind, 2, 6), tmp_path, "c.glb")
    assert a != _bytes(chimney.make_vent(kind, 3, 5), tmp_path, "d.glb")


@pytest.mark.parametrize("kind,variant", CASES, ids=IDS)
def test_size_and_budget(kind, variant):
    k = KINDS[kind]
    m = chimney.make_vent(kind, variant, chimney.LIBRARY_SEED).visual
    if kind == "mound":
        size = float(max(np.ptp(m.verts[:, 0]), np.ptp(m.verts[:, 2])))
    else:
        size = float(m.verts[:, 1].max())
    assert k.size_min <= size <= k.size_max, size
    assert 0 < len(m.tris) <= k.budget


@pytest.mark.parametrize("kind,variant", CASES, ids=IDS)
def test_smooth_normals_and_outward_winding(kind, variant):
    vent = chimney.make_vent(kind, variant, chimney.LIBRARY_SEED)
    m = vent.visual
    n = rockgen.vertex_normals(m)
    e = _edges(m.tris)
    ang = np.degrees(np.arccos(np.clip((n[e[:, 0]] * n[e[:, 1]]).sum(axis=1), -1, 1)))
    assert ang.max() <= chimney.SMOOTH_MAX_DEG, ang.max()
    v, t = m.verts, m.tris
    vol = np.einsum("ij,ij->i", v[t[:, 0]], np.cross(v[t[:, 1]], v[t[:, 2]])).sum() / 6
    assert vol > 0, "triangles wind inward"
    assert vent.pieces and len(vent.pieces) <= chimney.CONVCOL_MAX_PIECES
    assert all(len(p.tris) <= chimney.CONVCOL_PIECE_BUDGET for p in vent.pieces)


# Look-gate sheets drawn in the game by Godot (#1305), not by chimney_sheet.py, so the manifest does not list them.
LOOK_SHEETS = {"library_lit.png", "vent_plume.png", "vent_field.png"}


def test_manifest_matches_kinds_and_lists_every_file():
    got = [{k: v for k, v in e.items() if k not in ("triangles", "collision_pieces")} for e in MANIFEST["entries"]]
    assert got == json.loads(json.dumps(chimney.entries())), "kinds changed: rebuild with `uv run chimney.py --library`"
    on_disk = {p.relative_to(chimney.DEFAULT_OUT).as_posix() for p in chimney.DEFAULT_OUT.rglob("*")
               if p.suffix in (".glb", ".png") and p.name not in LOOK_SHEETS}
    assert on_disk == set(MANIFEST["files"])


@pytest.mark.parametrize("entry", MANIFEST["entries"], ids=lambda e: e["file"])
def test_committed_glb_is_reproduced(entry, tmp_path):
    vent = chimney.make_vent(entry["kind"], entry["variant"], entry["seed"])
    assert len(vent.visual.tris) == entry["triangles"]
    assert len(vent.pieces) == entry["collision_pieces"]
    assert_glb_matches(_bytes(vent, tmp_path), (chimney.DEFAULT_OUT / entry["file"]).read_bytes())


def test_review_sheet_is_committed_and_reproducible(tmp_path):
    assert (chimney.DEFAULT_OUT / chimney.REVIEW_SHEET).is_file()
    assert chimney_sheet.write(tmp_path / "s.png").is_file()
