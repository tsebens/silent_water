"""Import-dock overrides: kept across a rebuild, and `cadkit verify` warns (without failing) on a stale one."""
from cadkit import build, import_overrides
from tests.test_build import tree  # noqa: F401  (the fake tree fixture)

IMPORT = '''[remap]

[params]

_subresources={
"materials": {
"trim_black": {
"use_external/enabled": true,
"use_external/fallback_path": "res://x.tres",
"use_external/path": "uid://abc"
},
"%s": {
"use_external/enabled": false
}
}
}
'''


def glb_of(models):
    return models / "kit" / "knob" / "knob.glb"


def test_rebuild_leaves_an_existing_import_untouched_and_keyed_to_the_surface(tree):
    scenes, models = tree
    build.run("build", scenes, models)
    imp = glb_of(models).with_name("knob.glb.import")
    imp.write_text(IMPORT % "other")
    out = build.run("build", scenes, models)
    assert out["ok"]
    assert imp.read_text() == IMPORT % "other"
    assert import_overrides.overridden(imp.read_text()) == ["trim_black"]
    assert "trim_black" in import_overrides.surfaces(glb_of(models))


def test_verify_warns_on_a_stale_override_without_failing(tree):
    scenes, models = tree
    build.run("build", scenes, models)
    imp = glb_of(models).with_name("knob.glb.import")
    imp.write_text(IMPORT % "other")
    ok = build.run("verify", scenes, models)
    assert ok["ok"] and ok["warnings"] == []
    imp.write_text(IMPORT.replace("trim_black", "renamed_role") % "other")
    out = build.run("verify", scenes, models)
    assert out["ok"] and out["problems"] == []
    assert len(out["warnings"]) == 1 and "'renamed_role'" in out["warnings"][0]
