# Breakdown (concept #2004, arc #2122)

| Function / structure | Part | Decision |
| --- | --- | --- |
| open_close: hand wheel | `Valve` script on a local node; the wheel is a local GLB (`valve_wheel` has a pipe body) | local moving GLB, turns about Z |
| open_close: state, leaf swing, wheel wiring | `PressureHatch` (#2121) | reuse; root script |
| seal_lamp: green sealed | `indicator_lamp` (scaled 2x) | reuse; `closed_lamp` |
| seal_lamp: red open | `led_strip_alarm` (scaled 1.5x) | reuse; `open_lamp` |
| lamp housing beside the frame | | local solid (frame GLB) |
| clank | `SoundEmitter` with `hatch_clank.tres` | reuse; `emitter` |
| coaming, seal, hinge knuckles, bolts | | local solids (frame GLB) |
| leaf slab, face plate, rim, dogs, hinge barrels, wheel boss | | local solids (leaf GLB, hinge axis through its origin) |
