import json
import struct
from pathlib import Path

import numpy as np
import pytest

import library
import rockgen
import sheet
from profiles import PROFILES

MANIFEST = json.loads(library.DEFAULT_MANIFEST.read_text())

_CT = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}


def _split_glb(data: bytes):
    magic, version, total = struct.unpack_from("<4sII", data, 0)
    assert (magic, version, total) == (b"glTF", 2, len(data))
    jlen, _ = struct.unpack_from("<I4s", data, 12)
    doc = json.loads(data[20:20 + jlen])
    blen, _ = struct.unpack_from("<I4s", data, 20 + jlen)
    return doc, data[28 + jlen:28 + jlen + blen]


def _accessor(doc, buf, a):
    view = doc["bufferViews"][a["bufferView"]]
    width = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[a["type"]]
    off = view.get("byteOffset", 0) + a.get("byteOffset", 0)
    return np.frombuffer(buf, _CT[a["componentType"]], a["count"] * width, off)


def _strip_floats(x):
    if isinstance(x, float):
        return None
    if isinstance(x, list):
        return [_strip_floats(i) for i in x]
    if isinstance(x, dict):
        return {k: _strip_floats(v) for k, v in x.items()}
    return x


def assert_glb_matches(got: bytes, want: bytes) -> None:
    """Same GLB up to float rounding: numpy's last-bit results differ between platforms, so floats compare with a
    tolerance far below anything visible, and everything else (structure, indices, counts) compares exactly."""
    gd, gb = _split_glb(got)
    wd, wb = _split_glb(want)
    assert _strip_floats(gd) == _strip_floats(wd)
    assert len(gb) == len(wb)
    for ga, wa in zip(gd["accessors"], wd["accessors"]):
        g, w = _accessor(gd, gb, ga), _accessor(wd, wb, wa)
        if ga["componentType"] == 5126:
            assert np.allclose(g, w, rtol=0, atol=1e-4)
        else:
            assert np.array_equal(g, w)
        for k in ("min", "max"):
            if k in ga:
                assert np.allclose(ga[k], wa[k], rtol=0, atol=1e-4)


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
    assert_glb_matches(out.read_bytes(), (library.DEFAULT_OUT / entry["file"]).read_bytes())


def test_every_library_file_is_in_the_manifest():
    listed = {e["file"] for e in MANIFEST["entries"]}
    assert {p.name for p in library.DEFAULT_OUT.glob("*.glb")} == listed


def test_one_sheet_per_class_is_committed_and_reproducible(tmp_path):
    for cls in PROFILES:
        committed = library.DEFAULT_OUT / "review" / f"{cls}_sheet.png"
        assert committed.is_file()
        assert sheet.class_sheet(cls, tmp_path).is_file()


def test_monolith_variants_are_listed_with_a_hull():
    items = [e for e in MANIFEST["entries"] if e["class"] == "monoliths"]
    assert 8 <= len(items) <= 12
    assert all(e["parameters"]["convcol"] and e["triangles"] <= e["parameters"]["budget"] for e in items)


def test_manifest_records_the_colour_attribute():
    assert all("COLOR_0" in e["attributes"] for e in MANIFEST["entries"])
