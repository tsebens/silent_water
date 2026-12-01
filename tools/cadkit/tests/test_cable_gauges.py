import re

from cadkit import cable_gauges
from cadkit.library import REPO


def test_reads_the_three_gauges_from_the_table():
    g = cable_gauges.load()
    assert list(g) == ["field", "trunk", "hub"]
    assert cable_gauges.diameter_mm("field") < cable_gauges.diameter_mm("trunk") < cable_gauges.diameter_mm("hub")
    assert cable_gauges.sides("field") >= 3


def test_diameter_is_the_table_value_in_mm():
    assert abs(cable_gauges.diameter_mm("trunk") - cable_gauges.load()["trunk"]["diameter_m"] * 1000.0) < 1e-9


def test_cable_gland_script_holds_no_literal_cable_size():
    src = (REPO / "tools" / "cadkit" / "scenes" / "cable_gland.py").read_text()
    for g in cable_gauges.load().values():
        d = g["diameter_m"]
        for lit in (f"{d:g}", f"{d * 1000:g}"):
            assert not re.search(rf"(?<![\d.]){re.escape(lit)}(?![\d])", src), f"literal cable size {lit} in cable_gland.py"
