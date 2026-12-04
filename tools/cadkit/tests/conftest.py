"""Fast set and change-based selection of the slow tests (#2246).

`pytest -m "not slow"` is the fast set. `CADKIT_CHANGED=<file>` (or `--changed-from <file>`), a list of repo-relative
paths one per line, deselects the slow tests unless a changed scene or one that depends on it is named by the test's
`@pytest.mark.scenes(...)`; a change under `tools/cadkit/cadkit/` or to this file selects everything. Without the list
nothing is filtered.
"""
import os
from pathlib import Path

from tests import selection

SCENES_DIR = Path(__file__).resolve().parents[1] / "scenes"


def pytest_addoption(parser):
    parser.addoption("--changed-from", default=None, help="file listing changed repo-relative paths, one per line")


def _changed(config) -> list[str] | None:
    path = config.getoption("--changed-from") or os.environ.get("CADKIT_CHANGED")
    if not path:
        return None
    return [ln.strip() for ln in Path(path).read_text(encoding="utf-8").splitlines() if ln.strip()]


def pytest_collection_modifyitems(config, items):
    changed = _changed(config)
    if changed is None:
        return
    chosen = selection.selected_scenes(changed, SCENES_DIR)
    keep, drop = [], []
    for item in items:
        if item.get_closest_marker("slow") is None:
            keep.append(item)
            continue
        m = item.get_closest_marker("scenes")
        covered = set(m.args) if m else {selection.ALL}
        (keep if selection.slow_test_selected(covered, chosen) else drop).append(item)
    if drop:
        config.hook.pytest_deselected(items=drop)
        items[:] = keep
