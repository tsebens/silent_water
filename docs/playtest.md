# Playtest guide

The prototype asks one question: **is it tense and fun to coordinate a sub when talking is dangerous?**

## Setup

1. **Crew:** 3–4 players (4 is the target). One hosts.
2. **Voice:** talk over an external voice app (Discord or similar). The game measures each player's mic separately for noise. Use push-to-talk off or voice activity in the voice app, so the game hears what the crew hears. Use **headphones**, so the game's sounds don't leak into your mic.
3. **Build:** everyone needs the same commit and Godot 4.7.2 (standard, not .NET).
4. **Network:** the prototype has no Steam lobby yet. The host's port **24550/UDP** must be reachable: same LAN, a VPN such as Tailscale or ZeroTier, or a port forward.

Host:

```bash
godot --path . -- --host --name Tristan
```

Each crew member:

```bash
godot --path . -- --join <host-address> --name <your-name>
```

You can also launch with no arguments and use the dev connect menu.

To try it alone with several windows on one machine:

```bash
tools/launch.sh 4
```

To get a still of the game at a depth, without a window or a crew (software rendering works under `xvfb-run -a`):

```bash
tools/shot.sh outside_bow --depth 100 --light night --out /tmp/deep.png
tools/shot.sh pilot_eye --sheet 0,20,100 --out /tmp/sheet.png     # one image, captioned with the renderer
```

Cameras: the program's ids (`midships_forward`, `pilot_view`, ...), `pilot_eye`, `outside_<bow|stern|port|starboard|top|bottom>`.

## The dive

The **orders** are on the board on the aft bulkhead:

1. Scan Raindrop sensor array **S-7** on **shelf 2** (east wall, ~140 m). It has a red beacon and an acoustic **pinger** the sonar operator can find.
2. **Surface** for recovery.

You start floating at the surface with empty tanks. Flood to go down. The dive site is generated terrain (about 1.7 x 2.75 km, ground from 60 m to 650 m down) from a seed: `--seed <n>` on every instance (default `DiveTerrain.DEFAULT_SEED`). You start over the shallowest ground, outside the apex's territory. The array stands on its pad (the placeholder station-list entry `station_b`). Something big lives in the deep basin (its territory); it's blind and hunts by sound, and loses interest in noise made well past the territory edge.

A dive ends when you surface after the scan (success) or when it reaches you (loss). Either way, the dive resets after a few seconds.

## Stations

| Station | Where | What you do |
| --- | --- | --- |
| **Helm** | Bow, in the pilot well under the glass dome | Press **E** at the seat to take the helm (E again to stand). **W/S** throttle (it stays where you leave it), **A/D** rudder, **R/F** dive planes (F noses down). **A/D** turns even when stopped (side thrusters, which make some noise); the rudder adds more turn once you're moving. The dive planes only work with water moving over them. Gauges either side: depth, pitch, noise, heading, speed. A centre pod below the dome adds buoyancy (net vertical acceleration, sinking left), vertical speed (down left) and throttle (effective engine output, astern left; reads 0 inside the lever's dead zone). The **pilot's map** hologram in front of you is heading-up and centred on the sub (about 115 m around), with terrain, the objective, pins and sonar contacts. **Cabin lights** lever by your left hand dims the cabin so you can see out. You can't work other stations while seated, so call your orders out. |
| **Ballast** | Port wall, forward cabin, by the bulkhead | **FLOOD** valve (quiet) makes the sub heavier. **BLOW** valve (very loud, uses limited HP air) makes it lighter. Turn the handwheels by circling the mouse. Gauges: tank, HP air. The pilot can also run these from the helm with Numpad 8/2 or Page Up/Page Down. |
| **Sonar** | Starboard desk, forward cabin, against the bulkhead | Press **E** at the seat to sit; that puts the headset on. Circle the mouse on the **hydrophone wheel** to turn the listening bearing; the dial on the bulkhead shows where you're listening, and both maps show it as a yellow fan. **Scroll** to set an estimated range, **M** to mark a contact at that bearing and range on the shared chart. Only you hear the hydrophone, and you must say what you hear out loud. |
| **Map table** | Midships, port bay | The generated `map_table` station: a D-shaped top with a tall terrain relief (about 0.7 m, the dive site's full depth), a curved panel of light behind it and two work lamps. Walk up and use the console: roll the **trackball** to pan, push the **lever** up or down to zoom (it springs back), click the **toggle** to flip it and follow the sub (the lamp lights while following). Press **E** to lean over the hologram (cursor appears). **WASD** pan, **wheel** zoom, **Q / R** (or hold the **middle button** and drag) rotate the chart, **F** follow the sub, **1-4** pin type (waypoint, danger, last seen: apex, note), **click** place a pin on the terrain, **right-click** remove one, **E** step back. The operator stands: there is no seat. The sub arrow shows the heading. Pins, sonar contacts and the yellow sonar fan show here and on the pilot's map. |
| **Science station, SCAN module** | Starboard wall, midships (between sonar and countermeasures), left bay | **SCAN module's arm switch** (click to flip it): within ~30 m of the array, nearly stopped, it fills the SCAN ring in ~25 s. It's **loud** the whole time it's on. |
| **Engineering** | Aft compartment, through the bulkhead door | Engine gauge. The pilot sets speed; engineering's future job is engine upkeep. Life support is the rack of cylinders. |
| **Bilge** | Aft compartment, port side | **Pump** switch (click to flip it): removes leak water, but it's loud. |

**Leaks** hiss and spray. Find them by ear, then click and hold **steady** for 2 s to patch. A shaky patch doesn't last.

**Noise gauges** (one at every station): the red needle is the sub, the blue needle is the ocean. Red under blue means you're hidden.

## Controls

| Input | Action |
| --- | --- |
| Mouse | Look. The dot at screen centre lights up over anything usable and says what it is and how to use it. |
| Click (hold) on a control | Grab it; move the mouse to work it. The view holds still while the button is down. Ease it for quiet, slam it for a clank. |
| E | Take or leave a station: the helm, the sonar headset |
| WASD | Walk; at the helm, W/S throttle and A/D rudder |
| R / F | At the helm: dive planes (R rises, F dives) |
| Numpad 8 / 2 (or Page Up / Page Down) | At the helm: blow / flood while held |
| Space | Hop (clears steps and seat edges). Landing makes a thud, louder than a footstep |
| Shift | Sneak (quieter footsteps) |
| Esc | Release the mouse and let go of everything |

## What makes noise

Roughly loudest first:

- blowing ballast
- slamming controls
- hull strikes
- shouting
- the scanner
- the engine at speed
- the bilge pump
- normal talking and walking
- a leak
- flooding
- sneaking

Whispering and a still sub hide under the ocean. Vents mask you if you're close to them. They also deafen the sonar.

## The monster's tells

Every step up the ladder can be heard or felt:

| What you notice | What it means |
| --- | --- |
| Long, distant **moans** now and then | Unaware |
| **Moans more often**, moving around more | Patrolling: it heard something a while ago |
| **Grunts** | Curious: it's drifting toward a noise |
| Rhythmic **pulse trains** | Hunting: it's searching where it last heard you |
| A **roar** | Committed: it's charging where it last heard you. Go silent and move. |
| Low **rumble** you feel, then **shaking, flickering lights, creaking** | It's close |

Arousal fades about 30 seconds after you go quiet. Patrolling lasts a minute or two after that.

## Debug keys (playtests only)

| Key | What it does |
| --- | --- |
| F1 | Developer overlay: console (engine output and game events, including the host's on clients), 3D minimap (sub green, apex red, array yellow), and live sub, noise, apex and dive stats. Launch with `-- --dev-overlay` to start with it on. |
| F5 | Single-player mode: the helm also runs the ballast (Numpad 8 or Page Up to blow, Numpad 2 or Page Down to flood, while held). Turns on automatically when you host alone in a development build (start with `-- --crew` to skip that); F5 toggles it. |
| F4 | Switch the apex off or on for everyone (the host decides). While it's off, it's gone: no body, no sound, no hearing, no contact. Start the host with `-- --no-apex` to dive without it from the start. |
| F6 | Turn leaks on or off for everyone (the host decides). Leaks are off by default: while off, no spontaneous, hull-strike or near-miss leak opens. Start the host with `-- --leaks` to dive with them on. |
| (none) | Dives always start in day. Start with `-- --night` for the night preset. |
| F3 | Simulate normal speech on your mic |
| Shift+F3 | Simulate a shout |

## Terrain material lab

Open `src/lab/terrain_material_lab.tscn` in the editor and run it (F6). It is single-player and not reachable from a session. One strip of seabed in seven lanes, drawn with the game's terrain material: mud, mud to sand, sand, sand and gravel, gravel, gravel and rock, rock. It is where the sea floor's look is judged and tuned (M33, #2327).

Keys: 1 to 7 stand in front of a lane; V cycles the view (diver at 1.7 m, sub at 5 m, sub at 20 m); L cycles the light (a lamp on the camera at 120 m, the sun at 15 m, a lamp off to one side at 120 m, which shows each layer's sheen); T turns stochastic tiling on or off. The mouse and W A S D Q E fly the camera (right-drag to look).

`xvfb-run -a tools/terrain_material_sheet.sh [lamp|sun|side] [out.png]` writes a contact sheet, a row per lane and a column per view. The current sheets are in `docs/shots/2344/`. Add `--ripple <0-1>` to a `--shot` to draw the strip with a biome's ripple strength (#2333); the shots in `docs/shots/2333/` compare 1 and 0.2 on sand.

The terrain material reads its layers from one texture array and blends only the three heaviest layers at a pixel (#2332). `docs/shots/2332/` compares it with the old shader (separate samplers, all five layers) on the terrain shot patches. To time the two on your GPU, run the shot twice, with and without `--before`, and compare the printed means:

```bash
git show f24c259e:src/terrain/terrain.gdshader > /tmp/terrain_before.gdshader
```

```bash
tools/shot.sh terrain_hard --bench 120 --before /tmp/terrain_before.gdshader
```

```bash
tools/shot.sh terrain_hard --bench 120
```

`TerrainMaterial.layer_count = 2` blends only the two heaviest layers, which is cheaper again.

## Suit lab

Open `src/lab/suit_lab.tscn` in the editor and run it (F6). It is single-player and not reachable from a session. A greybox hard-suit diver walks a patch of seabed in first person through the helmet frame; the seabed has a panel, a valve and a hatch (props), a ledge to hop up and a gap to cross.

Keys: WASD walk, Q/E or the arrow keys turn, Space upward burst, F forward burst, R reset, O swap to the observer camera and back (the observer uses the shared demo camera's keys).

The panel on screen edits a copy of `src/player/diver_motion_tuning.tres` live; "Save as preset" writes it back to that file. Values:

- **Walking:** walk speed (top speed, m/s), acceleration and deceleration (m/s²), body turn rate and look turn rate (rad/s), step up height (tallest step walked up, m), slope speed effect.
- **Body:** body height and body girth (m).
- **Interaction:** reach distance (m), interaction start time, panel hold time, valve hold time (s).
- **Bursts:** burst up air cost and burst forward air cost (suit air), burst up impulse and burst forward impulse (m/s), burst cooldown (s), rise cap (m above the seabed), burst decay (m/s²), sink rate (m/s).

## Terrain tuning

The dive site's terrain is tuned in the Terrain Lab editor plugin, not in the game. See [`addons/terrain_lab/README.md`](../addons/terrain_lab/README.md) for its hotkeys, saved configurations and layers.

## Surfacing light

Ascend slowly through the last 50 m (zone 0). By day the water should visibly brighten well before the depth gauge reads near zero; by night (`-- --night`) the same cue should be there but subtle. Report whether either is too strong, too weak or too late. Presets live in `src/world/presets/`.

## During and after

- **Don't coach the crew** about talking quietly. Watch whether they start on their own.
- The host's game writes a **session log** (its path is printed at the start; it lives under the Godot user data folder, `logs/session_*.txt`). For each change in the monster's state, the log records how loudly it heard the sub and the **loudest things aboard at that moment**. Use it to answer "what gave us away?"

### Success criteria

1. Crews start whispering, calling out tersely and going silent without being told.
2. Players can tell where the monster is on the ladder from sound alone.
3. After a loss, the crew can say what gave them away. Check their answer against the log.

### Report

File a **Playtest feedback** issue (template in `.github/ISSUE_TEMPLATE`) and attach the session log. Put tuning numbers you'd change in the issue: most live in `SuspicionTuning`, `docs/noise.md` and `docs/apex_and_sonar.md`.
