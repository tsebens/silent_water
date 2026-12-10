"""Discover, build, check and verify the generated scenes.

One build script per scene, `tools/cadkit/scenes/<slug>.py`, each declaring:

    SLUG   the scene's name (the file's name)
    GROUP  kit | furniture | panels | stations | organics | equipment | facility_parts | facilities | vehicles
    USES   slugs of generated scenes it instances or reads (its dependencies)
    build() -> dict   make the solids, check them (cadkit.solids.expect), write GLBs, the .tscn and the entry

There is no list of scenes anywhere: adding a scene adds files and edits none. The build order comes from USES.

A build is all or nothing. The whole tree is built (or, given slugs, the closure `scope()` computes: the named scenes, everything that uses them, and everything any of those use), into a staging folder; a scene's checks against the scenes
it uses read their entries as just rebuilt. Files reach the repository only if every scene passes, so a change to a
shared part that breaks one of its users is never written. It takes a few seconds, and unchanged scenes come out
the same; `verify` and the promotion step compare GLBs and `component.yaml` within the drift tolerances of `cadkit.drift`.
"""
from __future__ import annotations

import importlib.util
import shutil
import tempfile
from pathlib import Path

import yaml

from cadkit import drift, facility_checks, import_overrides, library, mount
from cadkit.solids import GeometryError

SCENES_DIR = Path(__file__).resolve().parents[1] / "scenes"
TEXT_SUFFIXES = {".tscn", ".yaml", ".json", ".md", ".gdignore", ""}


class BuildFailed(Exception):
    def __init__(self, slug: str, message: str):
        super().__init__(f"{slug}: {message}")
        self.slug, self.message = slug, message


def discover(scenes_dir: Path = SCENES_DIR) -> dict:
    """Every build script in the folder, by slug."""
    modules = {}
    for path in sorted(scenes_dir.glob("*.py")):
        if path.name.startswith("_"):
            continue
        spec = importlib.util.spec_from_file_location(f"cadkit_scene_{path.stem}", path)
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        for attr in ("SLUG", "GROUP", "USES", "build"):
            if not hasattr(mod, attr):
                raise BuildFailed(path.stem, f"{path.name} does not define {attr}")
        if mod.SLUG != path.stem:
            raise BuildFailed(path.stem, f"SLUG {mod.SLUG!r} must match the file name")
        if mod.GROUP not in library.GROUPS:
            raise BuildFailed(path.stem, f"GROUP {mod.GROUP!r} is not one of {library.GROUPS}")
        modules[mod.SLUG] = mod
    return modules


def order(modules: dict) -> list[str]:
    """Slugs with every scene after the scenes it uses (alphabetical among equals, so the order is stable)."""
    out: list[str] = []
    state: dict[str, int] = {}

    def visit(slug: str, chain: tuple[str, ...]) -> None:
        if state.get(slug) == 2:
            return
        if state.get(slug) == 1:
            raise BuildFailed(slug, "dependency cycle: " + " -> ".join((*chain, slug)))
        state[slug] = 1
        for dep in sorted(modules[slug].USES):
            if dep not in modules:
                raise BuildFailed(slug, f"USES names {dep!r}, which has no build script")
            visit(dep, (*chain, slug))
        state[slug] = 2
        out.append(slug)

    for slug in sorted(modules):
        visit(slug, ())
    return out


def scope(modules: dict, names: list[str]) -> dict[str, str]:
    """{slug: reason} for a scoped run, in build order. Closed under USES.

    Reasons, in this order of precedence: "named" (asked for), "user" (uses a scoped scene, transitively, so a change
    to a part is checked against everything that uses it), "dependency" (used, transitively, by any of those; its
    entry is read from the staging root). Unknown names raise BuildFailed."""
    for name in names:
        if name not in modules:
            raise BuildFailed(name, f"unknown scene {name!r}; there is no tools/cadkit/scenes/{name}.py")
    reasons: dict[str, str] = {n: "named" for n in names}
    users = {s: [] for s in modules}
    for s, m in modules.items():
        for dep in m.USES:
            if dep in users:
                users[dep].append(s)
    todo = list(names)
    while todo:
        for u in users[todo.pop()]:
            if u not in reasons:
                reasons[u] = "user"
                todo.append(u)
    todo = list(reasons)
    while todo:
        for dep in modules[todo.pop()].USES:
            if dep in modules and dep not in reasons:
                reasons[dep] = "dependency"
                todo.append(dep)
    return {s: reasons[s] for s in order(modules) if s in reasons}


def stage(staging: Path, scenes_dir: Path = SCENES_DIR, only: dict | None = None) -> dict:
    """Build the whole tree (or only the scenes of `only`, a `scope()` result) under `staging`.
    Returns {slug: {"result": build()'s dict, "files": [Path, ...]}}."""
    modules = discover(scenes_dir)
    library.set_root(staging)
    library.register(modules)
    library.take_written()
    facility_checks.take_log()
    built = {}
    try:
        for slug in order(modules):
            if only is not None and slug not in only:
                continue
            try:
                result = modules[slug].build()
            except GeometryError as e:
                raise BuildFailed(slug, str(e)) from e
            except FileNotFoundError as e:
                raise BuildFailed(slug, str(e)) from e
            _check_facility_checks(slug, modules[slug].GROUP)
            built[slug] = {"result": result, "files": library.take_written(), "group": modules[slug].GROUP}
            _check_budget(slug, modules[slug].GROUP)
            _check_mounts(slug, modules[slug].GROUP)
    finally:
        library.set_root(library.MODELS)
    return built


def _check_budget(slug: str, group: str) -> None:
    """A scene's triangles, everything it instances included, against its group's budget (library.TRIANGLE_BUDGET)."""
    entry = library.entry(slug)
    counts = [entry["triangles"]] if "triangles" in entry else [s["triangles"] for s in entry.get("sizes", {}).values()]
    if not counts:
        raise BuildFailed(slug, "its catalogue entry has no `triangles`")
    if "bake" in entry:         # a baked scene's budget is its own `cap`
        budget, what = entry["bake"]["cap"], "the bake cap"
    else:
        budget, what = entry.get("triangle_budget", library.TRIANGLE_BUDGET[group]), f"the budget for {group}"   # a scene may carry its own approved budget
    if max(counts) > budget:
        raise BuildFailed(slug, f"{max(counts)} triangles; {what} is {budget}")


def _check_facility_checks(slug: str, group: str) -> None:
    """The facility geometry helpers (cadkit.facility_checks) are for `facilities` scenes only."""
    used = facility_checks.take_log()
    if used and group != "facilities":
        raise BuildFailed(slug, f"used facility checks ({', '.join(sorted(set(used)))}) but its group is {group}; they run only for facilities")


def _check_mounts(slug: str, group: str) -> None:
    """A station that declares its mounts (`mounts` in its entry) sets no instanced kit face on its host face."""
    if group != "stations":
        return
    found = mount.problems(slug, library.entry(slug), library.entry)
    if found:
        raise BuildFailed(slug, "; ".join(found))


def _rel(built: dict, staging: Path) -> dict[str, list[str]]:
    """{slug: [paths relative to the models folder]} of what a staged build generated."""
    return {slug: sorted(f.relative_to(staging).as_posix() for f in b["files"]) for slug, b in built.items()}


def _previous_files(models: Path, group: str, slug: str) -> set[str]:
    p = models / group / slug / "component.yaml"
    if not p.is_file():
        return set()
    doc = yaml.safe_load(p.read_text()) or {}
    return {f"{group}/{slug}/{name}" for name in doc.get("files", [])}


BAKED_MAP_SUFFIXES = ("_normal.png", "_ao.png", "_edges.png")


def promote(built: dict, staging: Path, models: Path = library.MODELS) -> list[str]:
    """Copy a passing staged build into the repository. Returns the paths that changed (relative to the models folder)."""
    changed = []
    for slug, files in _rel(built, staging).items():
        group = built[slug]["group"]
        for stale in sorted(_previous_files(models, group, slug) - set(files)):
            for victim in (models / stale, models / (stale + ".import")):
                if victim.is_file():
                    victim.unlink()
                    changed.append(stale)
        for rel in sorted(files, key=lambda r: not r.endswith(".glb")):      # GLBs first: a map follows its GLB
            src, dst = staging / rel, models / rel
            follows = rel.endswith(BAKED_MAP_SUFFIXES) and rel.rsplit("_", 1)[0] + ".glb" in changed
            if not dst.is_file() or (dst.read_bytes() != src.read_bytes() and (follows or drift.file_problems(dst, src))):
                dst.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(src, dst)
                changed.append(rel)
            imp_src, imp_dst = Path(str(src) + ".import"), Path(str(dst) + ".import")
            if imp_src.is_file() and not imp_dst.is_file():      # Godot owns an import file once it exists
                shutil.copyfile(imp_src, imp_dst)
    return sorted(set(changed))


def compare(built: dict, staging: Path, models: Path = library.MODELS, known: set | None = None) -> list[str]:
    """What differs between a staged build and the repository: the generated files are stale or were edited by hand."""
    problems = []
    for slug, files in _rel(built, staging).items():
        group = built[slug]["group"]
        for rel in files:
            src, dst = staging / rel, models / rel
            if rel.endswith(BAKED_MAP_SUFFIXES):
                glb = dst.with_name(dst.name.rsplit("_", 1)[0] + ".glb")
                problems += [f"{rel}: {p}" for p in drift.map_problems(dst, glb, src.with_name(glb.name))]
            elif not dst.is_file():
                problems.append(f"{rel}: missing; run `cadkit build`")
            else:
                found = drift.file_problems(dst, src)
                if found:
                    shown = "; ".join(found[:3]) + (f"; and {len(found) - 3} more" if len(found) > 3 else "")
                    problems.append(f"{rel}: differs from what its build script makes: {shown}"
                                    " (generated files are never edited by hand)")
        for stale in sorted(_previous_files(models, group, slug) - set(files)):
            problems.append(f"{stale}: no longer generated; run `cadkit build`")
    for entry in sorted(models.glob("*/*/component.yaml")):
        if entry.parent.name not in (built if known is None else known):
            problems.append(f"{entry.relative_to(models).as_posix()}: no build script for this scene in tools/cadkit/scenes/")
    return problems


def warnings(built: dict, staging: Path, models: Path = library.MODELS) -> list[str]:
    """Things worth a look that do not fail the build: stale Import-dock overrides (cadkit.import_overrides)."""
    out = []
    for files in _rel(built, staging).values():
        for rel in files:
            if rel.endswith(".glb"):
                out += [f"{rel}: {w}" for w in import_overrides.stale(models / rel)]
    return out


def run(mode: str, scenes_dir: Path = SCENES_DIR, models: Path = library.MODELS, slugs: list[str] | None = None) -> dict:
    """mode: check (build in staging, write nothing), build (and promote), verify (and compare with the repository).
    slugs: build only these scenes, their users and their dependencies (`scope`); nothing else is built, written or compared."""
    only, known = None, None
    if slugs:
        try:
            modules = discover(scenes_dir)
            only, known = scope(modules, list(slugs)), set(modules)
        except BuildFailed as e:
            return {"ok": False, "failed": e.slug, "error": e.message,
                    "note": "nothing was written" if mode == "build" else ""}
    with tempfile.TemporaryDirectory(prefix="cadkit-") as tmp:
        staging = Path(tmp) / "models"
        staging.mkdir()
        try:
            built = stage(staging, scenes_dir, only)
        except BuildFailed as e:
            return {"ok": False, "failed": e.slug, "error": e.message,
                    "note": "nothing was written" if mode == "build" else ""}
        out = {"ok": True, "scenes": {slug: b["result"] for slug, b in built.items()}}
        if only is not None:
            out["reasons"] = dict(only)
        if mode == "build":
            out["changed"] = promote(built, staging, models)
        elif mode == "verify":
            out["problems"] = compare(built, staging, models, known)
            out["ok"] = not out["problems"]
            out["warnings"] = warnings(built, staging, models)
        return out
