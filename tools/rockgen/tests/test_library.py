import json
import struct
from pathlib import Path

import pytest

import library
import rockgen
import sheet
from profiles import PROFILES

MANIFEST = json.loads(library.DEFAULT_MANIFEST.read_text())


def test_manifest_lists_8_to_12_variants_per_class():
    by_class = {}
    for e in MANIFEST["entries"]:
        by_class.setdefault(e["class"], []).append(e)
    assert sorted(by_class) == sorted(PROFILES)
    for cls, items in by_class.items():
        assert 8 <= len(items) <= 12, cls
        assert len({e["variant"] for e in items}) == len(items)


def test_manifest_matches_current_profiles():
    expected = library.entries()
    got = [{k: v for k, v in e.items() if k != "triangles"} for e in MANIFEST["entries"]]
    assert got == json.loads(json.dumps(expected)), "profiles changed: rebuild the library with `uv run library.py`"


@pytest.mark.parametrize("entry", MANIFEST["entries"], ids=lambda e: e["file"])
def test_committed_glb_is_reproduced_exactly(entry, tmp_path):
    out = tmp_path / entry["file"]
    r = rockgen.make_rock(entry["class"], entry["variant"], entry["seed"])
    rockgen.write_glb(r, out)
    assert len(r.visual.tris) == entry["triangles"]
    assert out.read_bytes() == (library.DEFAULT_OUT / entry["file"]).read_bytes()


def test_every_library_file_is_in_the_manifest():
    listed = {e["file"] for e in MANIFEST["entries"]}
    assert {p.name for p in library.DEFAULT_OUT.glob("*.glb")} == listed


def test_one_sheet_per_class_is_committed_and_reproducible(tmp_path):
    for cls in PROFILES:
        committed = library.DEFAULT_OUT / "review" / f"{cls}_sheet.png"
        assert committed.is_file()
        assert sheet.class_sheet(cls, tmp_path).is_file()
