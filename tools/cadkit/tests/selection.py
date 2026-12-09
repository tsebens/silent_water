"""Which slow tests a change selects. Pure functions over a list of repo-relative changed paths (#2246)."""
import ast
from pathlib import Path

ALL = "*"
LIBRARY_PREFIX = "tools/cadkit/cadkit/"
SELECT_ALL_PATHS = ("tools/cadkit/tests/conftest.py", "tools/cadkit/tests/selection.py", "tools/cadkit/pyproject.toml")
SCENES_PREFIX = "tools/cadkit/scenes/"
MODELS_PREFIX = "assets/models/"


def selects_everything(changed: list[str]) -> bool:
    return any(p.startswith(LIBRARY_PREFIX) or p in SELECT_ALL_PATHS for p in changed)


def changed_slugs(changed: list[str]) -> set[str]:
    """Scene slugs named by a build script (`scenes/<slug>.py`) or a generated folder (`assets/models/<group>/<slug>/...`)."""
    out: set[str] = set()
    for p in changed:
        if p.startswith(SCENES_PREFIX) and p.endswith(".py") and "/" not in p[len(SCENES_PREFIX):]:
            out.add(Path(p).stem)
        elif p.startswith(MODELS_PREFIX):
            parts = p[len(MODELS_PREFIX):].split("/")
            if len(parts) >= 3:
                out.add(parts[1])
    return out


def uses_of(scenes_dir: Path) -> dict[str, list[str]]:
    """slug -> its USES list, read from each build script without importing it."""
    out: dict[str, list[str]] = {}
    for f in sorted(scenes_dir.glob("*.py")):
        uses: list[str] = []
        for node in ast.parse(f.read_text(encoding="utf-8")).body:
            targets = node.targets if isinstance(node, ast.Assign) else [node.target] if isinstance(node, ast.AnnAssign) else []
            if any(getattr(t, "id", None) == "USES" for t in targets) and node.value is not None:
                try:
                    uses = list(ast.literal_eval(node.value))
                except ValueError:
                    pass
        out[f.stem] = uses
    return out


def with_dependents(slugs: set[str], uses: dict[str, list[str]]) -> set[str]:
    """`slugs` plus every scene that uses one of them, directly or through another."""
    out = set(slugs)
    grew = True
    while grew:
        grew = False
        for slug, used in uses.items():
            if slug not in out and out.intersection(used):
                out.add(slug)
                grew = True
    return out


def selected_scenes(changed: list[str], scenes_dir: Path) -> set[str] | str:
    """ALL for a library change, else the changed scenes and their dependents (empty for an empty list).

    Only a slug with a build script is a scene: a folder under `assets/models/` that cadkit does not build (a Tripo-route
    suit, say) selects nothing (#2287).
    """
    if selects_everything(changed):
        return ALL
    uses = uses_of(scenes_dir)
    return with_dependents(changed_slugs(changed) & set(uses), uses)


def slow_test_selected(test_scenes: set[str], selected: set[str] | str) -> bool:
    """A slow test runs if everything is selected, or it names a selected scene; "*" in its scenes means any selected scene."""
    if selected == ALL:
        return True
    if not selected:
        return False
    return ALL in test_scenes or bool(test_scenes & selected)
