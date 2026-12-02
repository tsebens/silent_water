# Breakdown (concept #2006, arc #2021)

| Function / structure | Part | Decision |
| --- | --- | --- |
| open_close: shared open state, sliding leaf, latch, grab handle | `SlidingHatch` (behaviour, #2020) on the panel root | reuse; `leaf`, `latch_lever`, `emitter`, lamps wired in the scene |
| seal_lamp: green shut, red open | `led_strip`, `led_strip_alarm` | reuse (instances; `closed_lamp` and `open_lamp`) |
| clank | `SoundEmitter` on `hatch_clank.tres` | reuse (a `Clank` node; the hatch fires it) |
| ladder_handoff | `Hatch.gate()` / `is_open()` | the behaviour offers the hook; nothing to build here |
| frame, rails, seal ring, bolts, latch boss, two pocket covers (right and left), the leaf and its recessed grab handle | | local solids (static, used once) |
| latch lever (arm, post, plate on the boss) | a `SwitchLever` node with its own arm GLB | local part: it moves, but is used once; no new behaviour |

Handedness is an instance setting: `handedness` on the root, with `PocketLeft` shown and `PocketRight` hidden for a left hatch.
