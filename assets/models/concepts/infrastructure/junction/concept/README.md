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

Layouts: `assets/models/facilities/{field,trunk,hub}_junction/program.yaml` (checked by `cadkit site`);
greybox renders in each one's `renders/blockout/`. All six paint-overs came back faithful at the first try.

## The network round (locked by Tristan on 2026-11-29)

Junctions are where the sub connects to the seabed network (#1001). Trunk and hub junctions dock the sub on the shared
**access cube** (#1007) a few metres in front of the vault: the sub settles onto the cube's roof for power and data,
and the crew can climb down into the cube and out of its side lock. Field junctions take a diver's lead in a socket on
the vault's side. Every vault carries a readout of the subnetwork's power and health beside its breaker hatch. Explored
on Nano Banana 2.1 (v7-v16, including a rejected overhead dock tower and a saddle on the vault's roof), finals on Pro
(#1000).

| File | View | Lineage |
| --- | --- | --- |
| `junction_hub_docked.png` | The hub from three-quarter: the vault, the cable fan, the sub docked on the access cube (**primary for the build brief**) | v17, Pro over the hub's `three_quarter` |
| `junction_trunk_docked.png` | A trunk junction with the sub docked on its access cube | v18, Pro over the trunk's `docked` |
| `junction_hatch_gap.png` | A diver's view of the breaker hatch and readout, in the gap between the vault and the cube | v19, Pro over the trunk's `diver_hatch` |
| `junction_field_socket.png` | A field junction: the readout and breaker hatch on the front, the lead socket on the side | v20, Pro over the field's `diver_socket` |
