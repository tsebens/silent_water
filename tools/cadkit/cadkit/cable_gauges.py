"""Reader for the seabed cable gauge table, `assets/network/cable_gauges.json`: the one place a cable's size is written.

Scenes that carry a cable (the gland stubs) take their size from here; no build script holds a literal cable size."""
from __future__ import annotations

import json

from cadkit.library import REPO

PATH = REPO / "assets" / "network" / "cable_gauges.json"
ORDER = ("field", "trunk", "hub")


def load() -> dict[str, dict]:
    """Every gauge entry by name (`field`, `trunk`, `hub`), as the JSON has it."""
    gauges = json.loads(PATH.read_text())["gauges"]
    missing = [n for n in ORDER if n not in gauges]
    if missing:
        raise ValueError(f"{PATH}: no gauge entry for {', '.join(missing)}")
    return {n: gauges[n] for n in ORDER}


def diameter_mm(name: str) -> float:
    """The gauge's cable diameter in millimetres."""
    return float(load()[name]["diameter_m"]) * 1000.0


def sides(name: str) -> int:
    """Sides of the gauge's cross-section."""
    return int(load()[name]["sides"])
