"""Import-dock material overrides (Advanced Import Settings -> Materials -> Use External) live in a GLB's `.import`,
keyed by the surface's material name. A renamed role in a build script leaves the override pointing at nothing.
`stale` finds those, so `cadkit verify` can warn (never fail: the override is Tristan's, not the build's)."""
from __future__ import annotations

import re
from pathlib import Path

from cadkit import drift

# `"name": { ... "use_external/enabled": true ...}` inside the `_subresources` dictionary Godot writes.
_ENTRY = re.compile(r'"([^"]+)"\s*:\s*\{([^{}]*)\}')


def overridden(import_text: str) -> list[str]:
    """Surface (material) names the `.import` text gives an external material."""
    return [name for name, body in _ENTRY.findall(import_text)
            if re.search(r'"use_external/enabled"\s*:\s*true', body)]


def surfaces(glb: Path) -> set[str]:
    """Material names the GLB has."""
    doc, _ = drift._parse(glb.read_bytes())
    return {m.get("name", "") for m in doc.get("materials", [])}


def stale(glb: Path) -> list[str]:
    """Warnings for `glb`'s `.import`: external overrides naming a surface the GLB lacks. Empty if none."""
    imp = Path(str(glb) + ".import")
    if not imp.is_file() or not glb.is_file():
        return []
    have = surfaces(glb)
    return [f"{imp.name}: external material override for surface '{name}', which {glb.name} no longer has"
            f" (a renamed role in its build script?); it is ignored until the name matches again"
            for name in overridden(imp.read_text()) if name not in have]
