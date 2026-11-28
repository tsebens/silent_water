# Junction: concept art

An unmanned site (#927): the power network's nodes, in three sizes (a major hub with heavy-gauge trunk cables, a trunk
junction, a field junction). A low concrete vault half-sunk in the seabed, cables in through heavy glands, one heavy
hatch over a bay of oversized breakers, a marker mast with an amber strobe, and route markers every 25 m along each
line: amber on a live line, a dim emergency red on a dead one. Locked by Tristan on 2026-11-28.

| File | View | Lineage |
| --- | --- | --- |
| `junction_primary.png` | Low along a dead line toward a trunk junction: red markers past the break, amber beyond | v3, a paint-over of the trunk junction's `along_line` |
| `junction_hub_overview.png` | The major hub from above, the sub tiny for scale | v6, a paint-over of the hub's `overview` |
| `junction_field.png` | Three-quarter of a field junction | v1, a paint-over of the field junction's `three_quarter` |
| `junction_breaker_hatch.png` | A diver at the trunk junction's breaker hatch | v4, a paint-over of the trunk junction's `diver_hatch` |

Layouts: `assets/models/facilities/{field,trunk,hub}_junction/program.yaml` (checked by `tools/facility_plan/site.py`);
greybox renders in each one's `renders/blockout/`. All six paint-overs came back faithful at the first try.
