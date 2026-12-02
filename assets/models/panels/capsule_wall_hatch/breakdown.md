# Breakdown (concept #2005, arc #2024)

| Function / structure | Part | Decision |
| --- | --- | --- |
| open_close: the lever on the leaf | `prime_lever` | reuse; `HingedHatch.lever` |
| open_close: the hinged leaf, its state, the ladder hand-off (`gate()`) | `HingedHatch` (#2023) | reuse; root script, `leaf`, `hinge_side` set per scene |
| seal_lamp: green when shut | `indicator_lamp` (scaled 2x) | reuse; `closed_lamp` |
| seal_lamp: red when open | `led_strip_alarm` (scaled 1.5x) | reuse; `open_lamp` |
| clank | `SoundEmitter` with `hatch_clank.tres` | reuse; `emitter` |
| capsule collar, seal ring, hinge straps, bolts, lamp plate | | local solids (frame GLB) |
| leaf slab, face plate, rim, hinge barrels, grab handle | | local solids (leaf GLB, hinge axis through its origin) |
| hinge side | | build parameter: `capsule_wall_hatch_left` and `capsule_wall_hatch_right` |
