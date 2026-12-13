# Control module: concept art

The **standard control module** (#2267; design note #2265): the one shell every major tool module's panel is built on. The tool bolts onto the hull outside, and its control module slides through a round hull opening, so its panel appears in the sub's wall. These are the locked layouts (Nano Banana 2.1).

| File | Notes |
| --- | --- |
| `control_module_arming_key.png` | The shell for a tool that needs arming: the **arming key** and a **guarded switch** (red flip-up cover, base glows when armed) side by side in the notch at the lower right |
| `control_module_no_key.png` | The shell for every other tool: the same notch, closed with a round blanking cap |
| `panel_blast_drill.png` | The **blast drill** (arming shell; hard instruments). Left: depth gauge with target marker, bit temperature. Centre: main lever (down, hold, up); bit-worn lamp and replace-bit button below it. Right: head selector (bit, charge, plug), head-up lamp, place, fill with its light bar. Bottom: the clear lamp. The guarded switch detonates |
| `panel_coring_drill.png` | The **coring drill** (no-key shell; screen-led). Left: a tall, narrow ground-radar column showing the layers, their thickness, the bit and the target line. Centre: feed and spin levers, each with a dial carrying a set-point marker. Right: bit condition, bit-worn lamp, replace bit, the breaking turn button and the core catcher switch |
| `panel_pile_driver.png` | The **pile driver** (arming shell; hard instruments). Left: a tall backlit ram gauge with the green strike window at the bottom, and the lockout lamp. Centre: pile depth dial with target mark, stroke counter, the big strike button. Right: the lean level and the trim stick. The guarded switch makes the ram live |
| `panel_lift_bag_rig.png` | The **lift-bag rig** (arming-key shell; hard pneumatic instruments). Left: a tall load-depth gauge from the seabed up, with a LIFT PROVEN tick. Centre: bag, air and ascent dials, and the big red valve handwheel with its open/shut scale. Right: the hose-strain light bar and valve-open lamp, then the **anchor group**: a raise/lower knob, a CONTACT lamp and the SET ANCHOR button under it. **The arming key and guarded switch are DISCONNECT**, the one step that cannot be undone; SET ANCHOR can be retried (#2265 round 35) |
| `panel_torque_socket.png` | The **torque socket** (no-key shell; screen-led). A wide screen shows a stylised diagram of the job: here a valve junction, each valve with how far open it is, flow arrows, the valve being driven boxed, a surge bar and the docked state. Below it the only fixed controls: the torque dial (red shear band), a general SELECT wheel (detented, push to confirm) and the big rate lever (open, stop, shut). The screen and status strip change with the mission; the fixed controls don't |
| `panel_net_tag_launcher.png` | The **net and tag launcher** (arming shell; screen-led). Left: a sonar screen with the creature's blip, its predicted path, the firing-solution diamond and the aiming reticle. Beside it a tall solution light bar. Right: the aim joystick and the net/tag load selector. The guarded switch fires |
| `panel_dredge_pump.png` | The **dredge pump** (no-key shell; screen-led). A wide sub-bottom profile screen: the sediment layers, the buried target, the zone to expose, the trench cleared so far and the nozzle. Below it: the sweep joystick, the suction lever (off to max), intake and motor dials, the proximity light bar and the reverse flush button |
| `panel_manipulator_arm.png` | The **manipulator arm** (no-key shell; camera-led). Two monitors: **WIDE** (a hull camera on the arm and the target, for rough positioning) and **WRIST** (down the claw at the grab handle, with two laser dots, for the final approach). Below: the hand controller, the GRAB (lit when a grab point is in reach) and RELEASE buttons, the HELD lamp and the LOAD dial. **The feeds are the point:** grainy, low-resolution black-and-white live video lit by the sub's floodlight, never a diagram or game graphics. **The arm is driven by direct key mappings** (WASD left, right, forward, back; Q/E down and up; grab and release on keys); the panel's hand controller and buttons **act out** those inputs, they are not the input |
| `panel_sonic_repeller.png` | The **sonic repeller** (no-key shell; screen-led). An oscilloscope with two waves: the amber **target** and the green **output**. FREQUENCY and AMPLITUDE knobs tune the output to match; the MATCH lamp lights while it is within tolerance. Beside the screen two tall bars: **CLEARING** fills quickly while matched and drains slowly while off, and **OUTPUT** rises by itself as clearing fills, its red top marked LOUD (the last stretch, which can draw threats). EMIT ON / OFF lets the operator go quiet (#2265 rounds 1 and 57) |

**What is fixed** (Tristan, 2026-12-07):
- **The shell:** a bulky rectangular steel block with chamfered corners and two grab handles, set in a heavy bolted ring.
- **The top row, the same on every module:** a guarded **power** toggle top-left, a **status strip** along the top edge, and the **deploy / stow** rocker top-right.
- **The tool plate:** one large, removable, **matte-black inset plate** filling the face below the top row, with a bolt-width steel margin at the sides. Its **lower-right corner is notched**, and the notch is the **same size on every shell**, whether it holds the key or the cap.
- **Arming:** the **key enables, the guarded switch acts.** Both sit in the notch on the shell's face; the switch's base glows while armed. Each tool decides what the switch does (blast drill: detonate; pile driver: ram live; net launcher: fire). A blanking cap fills the notch on shells without them.

**Why a plate:** each tool's controls and displays are built on its own plate, as one asset. The full control module is the shell, the key or cap, and the tool's plate set into the recess. Every plate has the same outline, so any plate fits either shell.

**What varies:** the plate. Some tools' plates are mostly digital (a screen), others mostly hard sensors (gauges, light bars, needles).

**Slips to ignore:** the key is drawn withdrawn (only the keyhole shows); the status strip's glyphs on the blank shells are placeholder; the depth scale numbers on the coring radar are placeholder. On the lift-bag rig: the CONTACT lamp is drawn lit while the strip says LOWER; the button reads SET (it is SET ANCHOR); the notch is drawn slightly taller than the shell's (the shell's outline is the standard). On the sonic repeller: the MATCH lamp is lit while the waves are not matched; the status strip is drawn green (amber is the standard); the top OUTPUT segment is lit red while the ones below it are not.

## Minor modules: the rack and the small control unit

Concept #2365 (design note #2265, rounds 43, 44 and 50). **Anything swappable has its own physical control**, so each minor tool module plugs a small control unit into the **minor module rack** (the science station's three bays).

| File | Notes |
| --- | --- |
| `minor_module_rack.png` | The rack: three numbered bays over a hand ledge. Two units fitted; bay 3 empty, showing its connector and guide rails |
| `minor_control_unit.png` | The **standard small control unit**, the shell every minor module's panel is built on. Empty plate |
| `unit_deployment_cradle.png` | The **deployment cradle** (sensor pods, beacons). A column of LOAD lamps (pods still carried), a GROUND lamp (green when the position is valid), a LOCKED lamp (the pod has bolted itself down) and the PLANT button, which drops, seats and starts the pod |
| `unit_sampling_probe.png` | The **sampling probe**. A tall SAMPLE tube that fills like a liquid level (the sample, or a reading's progress), a TEMP dial with a red band, a COOLING lamp (lit during a cool-down after overheating), and the RETRACT / EXTEND lever that pushes the probe into a vent and pulls it out to cool. Deploy / stow only puts the probe out from the hull |
| `unit_tow_winch.png` | The **tow winch**. A wide TENSION dial (green working band, red at the top), an IN / HOLD / OUT lever for the line, a LATCHED lamp (the line is on the tow eye) and a RELEASE button. The operator calls the tension to the pilot |
| `unit_camera_boom.png` | The **camera boom**. A small monitor of grainy black-and-white video (real video, as on the arm), a SHOT lamp (lit when the current view would satisfy an open shot), the SHUTTER button, and a LEFT counter (shots still to get) |
| `unit_side_scan_sled.png` | The **side-scan sled**. A green map screen of the survey area seen from above (scanned strips filled, the rest dark, a marker for the sub with a bar for the swath, gaps left dark), a HEIGHT meter with a green band, the SCAN switch and a PING lamp. The screen's job is to show the operator where the sub needs to be and whether it is there |
| `unit_water_jet.png` | The **water jet**. A POWER lever (LOW to HIGH), a PRESSURE dial with a green working band, and a square JET button |
| `unit_foam_injector.png` | The **foam injector** (the tool: `../../foam_injector/concept/`). A small monitor of grainy black-and-white video looking along the lance, with a crosshair and a FOAM bar under it; an AIM joystick (the cross slide, left-right and up-down); an EXTEND / RETRACT lever (the lance); a SEATED lamp; the PUMP button |
| `unit_foam_injector_alt_position.png` | **Alternative, not the locked design** (kept on Tristan's request, 2026-12-13). The same controls with no video: a small POSITION window shows a dot for where the carriage sits in the frame, and the operator looks through a viewport or works from the pilot's calls. The fallback if the video monitor proves too rich for a minor unit |
| `unit_grapnel_line.png` | The **grapnel line**. No video: a round aiming scope shows hook points as blips, and a LOCK lamp lights when one is in the centre ring. An AIM joystick, a red FIRE button, a HAUL lever (IN / OUT), a TENSION dial with a red zone, and RELEASE |

**What is fixed** (Tristan, 2026-12-10):
- **The same family as the major control module, smaller:** worn grey steel, the same top row (power top left, status strip, deploy / stow top right), a matte-black tool plate, an orange handle. A player should see at once that it is a control module, and that it is for a minor module.
- **Portrait**, where the major module is landscape: the quick way to tell them apart.
- **A slide-in cassette:** no round hull port. One horizontal pull handle across the bottom.
- **No notch and no arming key.** A minor module that needs arming carries its guarded switch on its own plate.
- **The plate varies per tool,** as on the major module: two to four controls.

- **Tool names:** not on the plates for now. If they are added, they go in one pre-set spot on the shell, not on each plate.

**Slips to ignore:** the status strip's glyphs are placeholder; the cradle's plate carries its name (see above); the probe's lever handle slightly overhangs the plate edge; the winch's needle sits nearer the red than a normal tow; the camera's LEFT counter reads 082 (it counts a short shot list); the side-scan screen draws the area as a plain rectangle (areas vary in shape) and its strips as straight lanes; the water jet's lever handle is drawn oversized; the foam injector's monitor shows the lance from the side (the camera looks along it); the grapnel's scope carries the word AIMING as well as the stick's AIM (one label is enough).
