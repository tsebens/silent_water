# Drone bay: concept art

An unmanned site (#927): a ribbed concrete hangar for three autonomous survey drones, usually with only one at home.
Three cradles on a charging spine face out of the open front; behind the hangar, a small sealed dry chamber (the bay's
console, breakers and a data coil reader: dry-space objectives) is entered through a diver's lock on its east side.
Lost drones lie out on the seabed, to be hauled home by hand; drones are launched from the sub's map table over the
seabed network (#1001). Locked by Tristan on 2026-11-28.

| File | View | Lineage |
| --- | --- | --- |
| `drone_bay_primary.png` | Into the bay: one drone racked in the west cradle, two empty cradles, the charging spine | v3, a paint-over of `into_bay` |
| `drone_bay_approach.png` | The approach from the front | v2, a paint-over of `approach` |
| `drone_bay_lost_drone.png` | Beside a lost drone on the seabed, the bay lit far off | v4, a paint-over of `lost_drone` |
| `drone_bay_three_quarter.png` | Three-quarter from the front | v1, a paint-over of `three_quarter` (it adds a second lost drone in the foreground) |
| `drone_bay_dry_chamber.png` | From behind: the dry chamber and the diver's lock | v13, a Pro refine of v12 (2.1) over `rear_three_quarter` |

Layout: `assets/models/facilities/drone_bay/program.yaml` (checked by `tools/facility_plan/site.py`); greybox renders in
its `renders/blockout/`. v6-v10 replay v1-v5's prompts on Nano Banana 2.1, the comparison behind #1000.

The dry chamber has since been shrunk to the shared dry maintenance cube, about 4 x 3 x 3 m (#1007, Tristan,
2026-11-29); the layout and greybox show the cube, while `drone_bay_dry_chamber.png` still shows the earlier, larger block.
