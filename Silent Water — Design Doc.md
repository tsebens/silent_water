# Silent Water — Design Doc

Nov 18, 2026 · @Tristan

## Overview

Silent Water is a first-person co-op submarine stealth game for a crew of four, with three also viable. The crew runs a small, old, well-built sub through deep-ocean dive sites while something enormous listens. Talking is how the crew survives, and talking is what gets them found.

**Inspirations:** Lethal Company (communication is the game; short runs grouped together), Darkest Dungeon (nested loops where every decision costs at several levels), Helldivers 2 (objective chains, difficulty-based scaling, in-world menus), Iron Lung (no HUD, physical instruments), and Barotrauma (the closest existing game: a co-op sub with stations and sonar).

### Design pillars

1. **Communication is the danger.** Control is split across stations so no one can run the sub alone. Coordinating means talking, and talking makes noise.
2. **Fight the small, flee the big** (Tristan, 2026-12-01, #1915; was "No fighting back"). Most of a dive is busy, manageable work with friction the crew can push against, including creatures they can genuinely fight off. Threats ramp up from there to ones that can only be deterred or dodged, and at the top to the apex, which can only be hidden from or outrun. The original dread is the far end of that scale, the dessert rather than the meal: players seek it out for what it pays.
3. **Physical over abstract.** Information comes from in-world instruments, and controls are worked by hand, wherever practical.
4. **Fair dread.** Death can be sudden but never unannounced. Every threat telegraphs its escalation.
5. **Decisions cost at every level.** A choice inside a dive affects the expedition, and expedition choices shape every dive.
6. **Multiplayer only.** No single-player mode. The game lives in the crew's interactions.
7. **Never break the facade.** Players grant enormous grace: they will take the world's word for almost anything. Nothing has to be exactly right, but nothing may contradict the world, because one out-of-place detail wakes the part of the mind that checks, and then the whole thing collapses. Ask "would anything here make a player stop and squint?", not "is this realistic?". A few well-chosen signals of a real place matter, and the absence of anything that jars matters more: a station built for ten has toilets, stores and a medical bay even though no objective needs them.

## Setting and tone

Something opened on the ocean floor, and it broke the world. Humanity survives, diminished, and holds the line with an aging network of deep-sea monitoring and containment infrastructure. When the network goes untended, things get worse, so crews keep going down.

- **Raindrop** (working name) is the organization that built and runs the network. The name comes from the Dinotopia proverb "one raindrop raises the sea."
- **Competent builders, overwhelming force.** Everything Raindrop built is overbuilt, labeled, redundant and maintained. It fails from age, pressure and attack, never from sloppiness. Damage reads as a siege: corrosion, crushing, things torn open.
- **Humanity is on the back foot.** Resources are thin and the network is overextended. Technology is industrial, mechanical and robust, closer to Zion in the Matrix films than to sleek sci-fi.
- **Mostly unmanned.** Sites are sensor arrays, cable runs, automated labs and drone bays. The loneliness should feel close to deep space.
- **The rift is never fully explained.** It is the source of the creatures and the reason they vary from site to site.
- **Infrastructure is an ally.** Restored stations can help the crew with deterrent pulses, places to top up air, or beacons. Fixing things gives the crew power.
- **Tone:** a measured thriller rather than gore horror, dark and scary at roughly Lethal Company's level. Cosmic, Lovecraftian, New England maritime. References: the film *Underwater* (2020), the SCP Foundation, and the game *Control*.

## Game structure

Play is three nested loops: a dive of about 30 minutes (a baseline, low-difficulty mission; harder missions run up to 60 to 70 minutes, Tristan, 2026-12-01, #1915), an expedition of 2–5 dives (about 1.5–2.5 hours), and the hub between expeditions. A fourth, outer loop is possible but deferred until dives play well.

&#91;embedded content: Nested loops · hub, expedition, dive\]

Hull damage and supplies carry from dive to dive within an expedition; repairs and restocking happen back at the hub.

### Dive

One descent, the objectives, and an ascent to the expedition ship. A dive ends when the sub surfaces or is lost.

**Descent target (decision 2026-11-27, #877; revised 2026-11-28, #887):** a fully flooded sub with no thrust or planes drops straight to 250 m at a terminal sink of about 2 m/s, in about two minutes (measured 124 s from the surface), and a full blow from depth rises in a comparable time (125 s from 250 m). M5.7 first set about 4.7 m/s (60 s), which played too fast. Only vertical drag (`drag.y`, now 0.15) changed; buoyancy, tank capacity and forward and sideways drag are as before (top forward speed was still about 3 m/s then; #1330 raised it to about 4.5 m/s with sharper turning and a ±60° pitch limit). Tristan expects to retune after play: how the pressure audio paces over the longer drop, and whether 2 m/s feels right.

### Expedition

- The crew picks a region, each with a difficulty, and loads the expedition ship's limited cargo.
- The ship travels between dive sites, each with its own difficulty. Before each dive, the crew loads the sub's smaller cargo from the ship.
- Hull damage, supplies and cargo carry over between dives. Whatever is left at the end comes home.
- The expedition saves between dives, so a crew can stop and resume later, even with a different player.
- **Routing is an open question.** The lean is Lethal Company–style free routing, where your current site changes the travel cost to the next, over a locked node map. Decide once the dive loop is proven.

### Losing the sub

- **A lost hull is gone** (Tristan, 2026-12-02, #2093). Hulls are **bought** at the hub, so losing one costs something real: the crew loses the dive, everything aboard, the hull and **the upgrades fitted to it**. The crew carries on in another hull they own, or buys one. Free replacement hulls were rejected because they would make deliberately sinking a battered sub the cheapest repair.
- If the crew has no hull fit to dive, the expedition ends and the ship's cargo comes home.

### Hub and progression

- The hub is an island outpost, one of many rather than the last. It is a physical place the crew walks around: a dockyard, a supply depot, and a map table for choosing expeditions.
- Earnings go to repairs, then consumables, then upgrades.
- **Two currencies** (draft, Tristan, 2026-11-28, #1008): **points**, the base reward, spent on repairing the sub, adding modules and upgrading systems; and **data**, spent on unlocking new items. Missions pay different mixes: routine maintenance (a breaker, a splice) pays good points for the time and no data; a science lab repair pays some data; a sample retrieval or a rescue pays a lot of data, but only once the samples or survivors are brought back to the surface.
- **No hard locks.** Every region is open from the start; gear decides what is reachable. Hard limits are the hull's pressure rating and the ship's range. Soft limits are air, fuel and engine efficiency.
- Sub upgrades include engines, air tanks, ballast, lights, sonar, and mounts like a drone clamp or capture net. Ship upgrades cover cargo, range and speed.
- **Every upgrade costs noise, space, power or weight.** Limited mounting points force a loadout choice. Gear can make the sub quieter, but nothing makes noise stop mattering.
- **Challenge scales with depth.** Better gear reaches deeper water, and deeper water is harder, which avoids the late-game ease of games like Dredge.
- **Variety over a fixed experience** (Tristan, 2026-12-01, #1915). Missions sit on an **intensity ladder**, from routine work through harassed and demanding dives to extreme ones in the apex's territory, with reward rising with risk; types and modifiers vary them. **Each diver chooses their own loadout**: a suit with a depth rating (the trunk will not open below it, and a suit pushed past it fails fast) and a few tools. **Sub classes** trade speed, cargo, depth rating, noise and mount points (a fast scout, today's workhorse, a slow heavy hauler), and **every class carries a crew of four**. Each of these is its own design thread.

## The sub and crew

The target crew is four. Three should be able to run the same sub at a lower difficulty; two is not a design target. Difficulty scales the world, never the sub, following Helldivers 2 rather than Sea of Thieves.

### Sub classes

Agreed 2026-12-02 with Tristan (#1915; the scout's layout is #1998). Three hulls, each crewed by four (three viable). No class is strictly better: the mission mix and the map decide the pick. Hulls are **bought at the hub** (data unlocks a class, points buy a hull); the crew starts with the workhorse and takes **one sub per expedition**. **Modules move between hulls** of matching mount size; **upgrades stay with the hull** and are lost with it.

| | **Scout** | **Workhorse** (today's sub) | **Heavy** |
| --- | --- | --- | --- |
| Identity | Quiet, nimble, carries little | The all-rounder | Loud, tough, hauls and does industry |
| Mounts | 1 major (or 2 minor) | 1 major + 2 minor | 2 major + 2 minor |
| Speed | Fastest, and quickest to turn | Medium | Slowest at everything |
| Noise | Lowest | Medium | Highest |
| Robustness | Lowest | Medium | Highest |
| Survivor seats | 1 | 2 | 4 |
| Cargo | Small | Medium | Large |

- **The scout's hull** (built, #2186; `assets/models/vehicles/scout/program.yaml`) is about 8 m long, 3 m wide and 4.6 m from belly to top: the shortest and narrowest hull, but tall. The height is what lets two levels stack, both walkable at the workhorse's head clearance (2.0 m). A level top, a deep rounded belly, a high narrow tail ending in a shrouded duct, and one acrylic dome low at the bow.
  - **Layout.** The cockpit is in the dome, two pilots seated side by side, reached by a door from the lower forward room only. One ladder shaft on the centreline, a little aft of amidships, runs from the roof hatch to the belly hatch and opens by a hatch onto each of four rooms. Lower level: the forward room (map table, life support, the survivor seat) and the stern room (suit lockers, bilge pump). Upper level: the forward room (science module station, beside the side module plate on the starboard hull) and the stern room (breaker panel, backup ballast). The tail is not walked.
- **The main trade-offs are speed, noise and robustness.** Every class can reach every depth for now; whether hulls should differ in depth is open (#2048).
- **Robustness** is the hull's damage capacity and how often hits cause leaks or trip breakers. Armour is a module.
- **One power system for all.** Every class uses the battery and fuel generator; classes vary its size, power and weight, not its type, so the three feel like they come from the same place. The scout leaves out the generator for a bigger battery (#1998). A small reactor is shelved for a future family of subs (#2081).
- **Fight the small, flee the big, per class:** the scout flees best and fights worst; the workhorse's one major mount is the work tool or the countermeasures; the heavy can't flee well, so it is the only class that can fit a work tool and countermeasures or armour together.
- **The heavy's own systems** come from what it is, not from wanting more work:
  - **Watertight compartments.** Bulkhead doors split the hull. A breach floods one compartment, and someone shuts its doors to contain it; open doors let the flood spread, shut doors cut the crew's routes. This is how the heavy survives what would sink the workhorse.
  - **Cargo trim.** In its long hull, where heavy salvage is stowed tilts the sub. The pilot fights the trim until the load is moved or the trim tanks are pumped.
- **How divers leave each class** (open hatch or lock-out cycle, and a two-diver chamber for the heavy) is open (#2049).
- Three classes for now; more may come later.

### Stations

There are more jobs than people, so the crew keeps moving between stations, and moving makes noise. Start with one all-rounder sub.

| Load | Station | What it involves |
| --- | --- | --- |
| Constant | Pilot | Steering, diving planes, engine speed (throttle) and ballast; rarely leaves the seat |
| Dominant | Sonar | Hands-on listening and pinging; the only person on the hydrophone |
| Midway | Electrical | The breaker panel: power management and silent running, the battery and the generator, resetting trips, replacing blown breakers, repairing damaged lines (see *Power and electrics*, #533) |
| Rounds | Engineering | Staying afloat by hand: the manual ballast backup (flood and blow wheels, for when the pilot's control is lost; the pilot runs ballast directly, #445), the emergency drop-weight release, and the bilge: an electric pump switch and a quiet manual lever pump |
| Rounds | Life support | Swapping CO2 scrubber canisters, watching O2 (see *Life support* below) |
| Rounds | Leaks | Finding leaks by ear and patching them |
| Rounds | Countermeasures | Decoys and noisemakers; replaces the original concept's weapons station |
| Rounds | Science | Data gathering at three module bays (#529): each bay takes any of four instruments, SCAN, SWEEP, PROBE or CAMERA (default fit SCAN, SWEEP, CAMERA). One operator steps up like at the map table, picks the active module with left/right, works it with mapped keys, and steps back with E or Esc. Each module's screen shows how well it is going, the time left, and what would help |

The original concept also had a charts station. It became the **map table** (M7): a holographic terrain display built into the port wall of midships, with a standing operator who moves the camera and standing observers who drop pins. Everyone at the table stands; whoever steps up leans over it, about 0.25 m below the standing eye and 0.15 m further over the table, the same for everyone, and the hologram is tuned for that leaning eye height. Only the operator's console and keys drive the camera; observers step up at two points either side of the operator and place and remove pins (concept in `assets/models/map_table/concept/`). The hologram is a low relief of contour lines lying on the tabletop, with a curved panel of light along the back edge as a backdrop (round 6, #380). The relief has crisp cut edges: translucent side faces run from the terrain's surface at the outline down to the flat base plane, carrying the contour bands, so the displayed area reads as a cut-out block with a cross-section at its edge (#1783). The pilot hologram shows the same. There is no slab under it. The operator pans with a trackball, zooms with a lever and follows the sub with a toggle; rotation is on mouse and keyboard, and the console's knob is decoration. The starboard wall carries the working stations, bow to stern: sonar turned to the hull, the science station (three module bays over a hand ledge; to become the **minor module rack**, where each fitted minor tool module plugs in its own small control unit: anything swappable has its own physical control, and the keyboard is only for what is always aboard; Tristan, 2026-12-10, #2365), and countermeasures at the aft end against the bulkhead, no longer facing the table (#586). The port side keeps the way out: the lock-out trunk's hatch on the centreline just astern of the table, with four suit lockers (#1831) and the tower ladder aft of the table on the port wall. The pilot has a heading-up hologram of the same shared chart, in the same display model: a disc about three quarters of the gap between the two forward wings, floating between them with an emitter on each wing's inner corner (Q toggles it, the wheel zooms over the table's range, #1850; both work only while seated). Its on or off state and zoom belong to the station, not the pilot: it is on at the start, stays as the last pilot left it, and is synced to every peer. The hologram not hiding the sub (#455) and stipple marks (#1644) are separate drafts. It shows **exactly the same picture** as the table, network layers included, and changes with it (for example when the sub connects to the network), always centred on the sub at a closer zoom and a narrower scope by default (Tristan, 2026-11-30, #1059). Commanding networked sites stays at the table, by number keys (a physical EXECUTE button on the console is deferred until number keys prove insufficient: Tristan, 2026-12-01, #1670).

### Tool modules

Draft (#1917, #2265; concepts #2267 and its sister plates, #2365). The sub carries **tool modules** on its mount points: 20 in all, 12 major and 8 minor. Which to bring is the loadout choice.

- **The rule for controls** (Tristan, 2026-12-10): **anything swappable has its own physical control. The keyboard is only for what is always aboard.** Where a control is worked by mapped keys (the manipulator arm's hand, for example), the physical control on the panel acts the input out.
- **Major modules have a control module:** a standard panel in a hull bay, worked by its own operator.
  - **The shell** is worn grey steel with a fixed top row: **power** (top left; a module draws power while on), a **status strip** that prompts the current step, and a **deploy / stow** rocker (top right).
  - **The tool plate** is a large, removable matte-black plate that fills the face below the top row. Every plate has the same outline, notched at the lower right. Each tool's controls are on its own plate, so a control module is the shell plus a plate.
  - **The notch** holds either the **arming pair** (an arming key and a guarded switch under a red flip cover, whose base glows while armed: **the key enables, the switch acts**) or a blanking cap of the same size. The arming pair is for the one step that cannot be undone or must not happen by accident: detonating the blast drill's charge, making the pile driver's ram live, firing the launcher, disconnecting the lift-bag rig's hose.
  - Concept art: `assets/models/concepts/sub/control_module/concept/`.
- **Minor modules plug into the minor module rack** (#2365): the science station's three bays, so at most three minor modules a dive. Each has a **small control unit** of two to four controls on one standard shell, worked by a second crew member in coordination with the pilot. A major mount can hold two minor modules instead.
- **The foam injector is an injection lance on a cross slide** (Tristan, 2026-12-13; `assets/models/concepts/sub/foam_injector/concept/`). A rubber cup presses over the damage and foam is pumped through it. The operator slides the lance left-right and up-down on a frame bolted to the hull and extends it until the cup seats; the pilot only brings the sub roughly into place.
- **The sub is stationary by default** while a major tool works: the pilot puts it where it needs to be and waits. The drills and the pile driver require it; the dredge pump merely works better still. Piloting is part of the job only for a small set: the launcher, photography, surveys, towing, cable laying and plume sampling.
- **The lock point** (#2314): a fixture the sub latches onto with its docking port, the same mechanism and the same action as a docking point, with **nothing on the other side**. It only holds the sub still, so the pilot can let go. First use: the landing pad in front of a valve face.
- **What a mistake costs:** tools never wear out. A mistake mostly costs **time**, sometimes **noise**, sometimes the pay grade. See "Mission types" for the shared rules.
- **Stars** rate each tool on each mission type it covers:
  - **★★★:** the tool does the whole job from inside the sub.
  - **★★:** the tool does most of it, with a crew step (usually a diver).
  - **★:** the tool makes the job possible or easier; the crew, or another tool, does most of it.
  - A module that covers a mission always beats any hand tool at it, or nobody would spend a mount on it.
- **Narrow tools get weak second and third uses,** to soften the cost of bringing them. The intended trade: one tool that is excellent at one job and poor at two others, against two tools that do all three well and take more space. A tool covers at most three mission types; the manipulator arm, the generalist, is the exception with six.
- **The balance model** (hidden from players): each module has 15 points; one, two or three stars cost 1, 3 or 6; what is left buys traits (noise, power draw, weight, drag, deploy time, reach, robustness). Hand tools have 10 points and cover at most two mission types. The current matrices are in #1917.

**The plates designed so far** (each is its own concept issue; the panel is a small procedure, not a test of reflexes):

| Tool | What the operator does |
| --- | --- |
| Blast drill (#2269) | Drill to depth watching bit temperature; place the charge; plug the hole; clear; detonate with the arming pair. All hard instruments. |
| Coring drill (#2273) | Read the layers on a tall ground-radar column and set feed and spin to each; at depth, snap the core, set the catcher, pull up slowly. |
| Pile driver (#2274) | Make the ram live with the arming pair; strike at the bottom of the ram's travel (the rhythm); trim the lean between strikes. |
| Lift-bag rig (#2275) | Lower the anchor on its hose; SET ANCHOR on contact; fill the bag through a slow valve; close the valve; disconnect with the arming pair before the hose tears. |
| Torque socket (#2277) | Pick a valve on the screen (the socket moves to it and seats); break it loose; turn it with an eye on surge. |
| Net and tag launcher (#2288) | Keep the reticle on the firing solution the sonar operator's bead builds; fire with the arming pair. Net or tag by selector. |
| Dredge pump (#2289) | Sweep the nozzle through the layers shown on a sub-bottom profile; flush clogs; ease off near the target. |
| Manipulator arm (#2298) | Drive the hand like a vehicle (WASD, Q/E) watching two grainy video feeds, wide and wrist; GRAB when in range. A held object never slips. The arm is a crane, not a fine instrument: tolerances are generous. |

Still to design: the cutting arm and cable reel plates. The welding arm is on the no-key shell: nothing it does is irreversible, so it has no arming step. The sonic repeller's plate and all eight small control units have art (`assets/models/concepts/sub/control_module/concept/`).

### Controls

- **Mapped keys for active stations; physical controls mirror them** (#532, 2026-11-26). "Physical by default" felt clunky and disruptive in practice. A station that needs a lot of active input (the pilot) is driven from mapped keys, and its physical controls stay for texture and feel but move with the input rather than carry it: the pilot's joysticks follow W/S, A/D and R/F.
- **Discrete controls stay physical**, worked with the mouse: switches and breakers are clicked, levers are moved, the ballast valves stay wheels. **Deliberate slow work** is done by occupying a station with a simple held or repeated key (the manual bilge pump), not by fiddly manipulation.
- **Discrete, occasional actions stay with the station that owns them.** The pilot's own driving is not split across the crew: engine speed moved to the pilot's throttle in M7, because an order telegraph made driving feel sluggish, and ballast followed (#445, 2026-11-25): calling every depth change back to the engineer was too clunky. The pilot blows and floods the tanks from the keyboard; the ballast valves in engineering stay as the manual backup. Side thrusters let the sub turn in place, at a noise cost.
- **Speed of movement sets noise.** Easing a lever is quiet; slamming it clanks.
- **No HUD by default.** In-world screens the camera zooms into, like Helldivers 2's map table, are fine where a physical version is impractical. Prefer handling cargo physically over grid inventories. The one display fixed to the view is the **dive helmet's**: a diver in a suit reads their O2 and a small map on the inside of the helmet (Tristan, 2026-11-30, #1826).

### Weight and buoyancy

- Everything has weight: the sub, its loadout, cargo, salvage, crew and rescued survivors.
- **Survivors:** each rescued survivor adds 80 kg (placeholder, tunable: `SurvivorsAboard.mass_per_survivor_kg`). The sub controller feeds the total to the physics model as a separate survivor mass term, so the sub rides heavier, has less reserve buoyancy and needs more ballast air to hold depth.
- Weight limits buoyancy and climb rate. A failed ballast tank can leave an overloaded sub unable to rise.
- Ways out: ditch salvage, or release emergency drop weights once, as real deep-sea subs like Alvin can. The release is a guarded emergency button at the engineering station, and it **costs** something real, so it is not the default way to end every dive (what it costs is open).
- Optional: crew position shifts the sub's trim, and the pilot has to correct.

### Damage and repair

- Leaks hiss and spray, and are found by ear.
- **Field patch:** free but uses a quick spatial mini-game; its quality sets how long it holds.
- **Instant patch:** a strong consumable that takes cargo space.
- **Welded plate:** a permanent fix, but heavy cargo, and welding is loud, so it has to be timed.
- Hull damage lowers the sub's safe depth, and breakdowns grow more frequent with pressure.

### Power and electrics

Decided 2026-11-26 (#533). The electrical station's design is #534.

- **One electric motor** always drives the propeller. **A battery** (0 to 100%) powers everything; it holds a good charge, but not a whole mission's.
- **A generator** charges the battery. It is **loud**, an attractant though not map-wide. On the generator the motor has full power. **On the battery alone** the motor's power is capped: drag rises steeply with speed, so a cap near 40% of power still gives about 75% of top speed. That is very quiet, slower, and limited in range. It is a starting model, to be retuned in play.
- **Noise:** the motor still makes noise, much less than the old engine, so staying still still pays. The generator is the loud part.
- **Battery empty:** everything electrical stops (motor, ventilation and scrubber fans, lights, the electric bilge pump) until power is back. Small **emergency lights** stay on.
- **Refills:** O2, ballast air and charge are refilled when docked at powered stations. There is no air compressor: underwater there is no air to compress.
- **Breakers:** one per powered system, on the electrical station's panel. Switching a breaker off saves power **and** noise, so silent running is working down the panel (see *Hiding*).
- **Faults:**
  - Hits, flooding and **overloading a circuit** trip breakers, and the engineer resets them. What an overload looks like in play is still to be designed.
  - Repeated trips wear a breaker out until it **blows**; it is pulled and replaced from a **spare supply** (a consumable).
  - A **damaged line** keeps tripping until it is repaired at the break, which sparks and sputters so it can be found.
  - Tuning must keep this from becoming a chore.
- **Upkeep:** the only "engine upkeep" is **generator heat**: run hard, it heats and must rest. It is mild, not a recurring chore. The motor needs none.

### Life support: CO2 and O2

The sub's air is two numbers: **CO2 mass** and **O2 level**. Neither is modelled physically; both are one
variable for the whole hull.

**CO2.** Every crew member breathing the sub's air adds CO2 at a fixed rate. Crew outside the sub, or inside
but wearing diving gear with its own O2 supply, add nothing. The scrubber removes CO2 from the same pool. The
level that matters is concentration, computed from the sub's free air volume and the CO2 mass it holds, in
real-world ppm, so that the effect thresholds below can be taken from the literature and the rates tuned
for pacing without the thresholds moving.

**Scrubbers.** CO2 is removed by scrubber canisters: cylindrical consumables sitting in the life support
station's active ports. Each is a perforated cylinder full of absorbent beads.

- A fresh canister starts at 100% effectiveness and has a fixed total CO2 capacity.
- Its absorption rate holds almost flat as it fills, then falls off steeply near the end: like a battery's
  voltage under discharge, flat until about 85 to 90% and then dropping fast. Proposed curve, with saturation
  *s* from 0 to 1: effectiveness is 1 until *s* = 0.85, then follows a smooth S-curve to 0 at *s* = 1. The
  maximum absorption rate of one fresh canister is at least the full crew's output, so a fresh scrubber holds
  CO2 steady or draws it down.
- **Reality check.** This is how real absorbent canisters behave. Soda lime and lithium hydroxide beds
  remove CO2 almost completely until the reaction front reaches the end of the bed, then the escaping CO2
  rises along an S-shaped "breakthrough curve"; rebreather and submarine literature defines a canister's
  useful life by that breakthrough point, which lands at roughly 70 to 90% of the chemical's theoretical
  capacity depending on flow rate, temperature, humidity and channelling. Cold and high pressure cut both
  the rate and the usable capacity. Rebreathers even monitor the reaction front with a "temperature stick"
  down the bed, which is a good real-world cousin of the station's saturation gauge. Anchoring numbers: a
  resting person produces about 0.9 kg of CO2 a day (about 20 L/h, 38 g/h), more with exertion; soda lime
  holds about 110 to 140 L of CO2 per kg in practice, lithium hydroxide up to 0.92 kg per kg in theory. In
  one test a single 3.8 kg soda lime canister fed one person's output let a sealed chamber reach 1% CO2 only
  after 8 hours and 2% after 22. The game compresses time; the shape is what we keep.
- The beads darken as they saturate, from pale off-white through brown to near black, so a spent canister
  looks spent.
- A ring of lights round the top of the canister (about 300 degrees of it) shows remaining scrubbing power
  by how many are lit and their colour: all lit and green when fresh, fewer and yellow as it is used, few and
  red near the end. It must be readable when only the top of the canister shows.

**The life support station.**

- A **wall unit against the port-side hull of engineering**, where the layout puts life support, not against
  the aft bulkhead. The **O2 tank gauge** is on the same panel. Concept record and the locked art:
  `assets/models/life_support/concept/`.
- **Two active ports** side by side in a chamfered alcove at chest height. Each is a **minimal open
  cradle**: a shallow socket the canister stands in, lifted straight out and dropped back in, with no door and
  no pivot. Each port has its own **vertical linear gauge** that shows the canister's remaining
  capacity: a fresh canister is a full green bar that drains, green above 50% remaining, yellow from 50% to 15%,
  red below 15% (colour coding collapses under stealth red, so the
  gauge and the canister rings still need the red-light check noted in `docs/palette.md`). The gauge is a
  new base asset. A pivoting carriage that tilts the canister out toward the player (Tristan's diagrams in
  the concept folder) is a possible future upgrade to the swap's feel, not part of the design.
- A **double-needle rate gauge** on the panel, so the crew can see whether they are winning: the
  **capacity needle** shows the maximum rate at which the scrubbers can currently remove CO2 (the sum of
  both active ports' rates at their present saturation), and the **production needle** shows the rate at
  which the crew are producing it (breathing crew times the per-crew rate). Production above capacity means
  CO2 is rising, however the tank reads now. The capacity needle shows the achievable maximum rather than
  the actual removal rate, because a fresh scrubber removes exactly what is produced and no more, and a
  needle that merely tracked the production needle would be confusing. It is the shared gauge's existing
  two-needle form, in the palette's existing readout colours; no new swatches.
- **Six storage holes** in the unit's upper panel, above the alcove, in two rows of three. Canisters drop in
  and leave only their tops and light rings visible, at about head height. Whether the holes angle toward
  the player so the rings read from the aisle is open.
- On spawn the two active ports hold fresh canisters and storage holds four fresh spares, leaving two holes
  empty for the first spent pair. Fresh canisters are a finite supply until resupply at the hub.
- **Swap:** lift the spent canister out of its cradle, drop it into an empty storage hole, lift a fresh one
  from storage, drop it into the cradle; the port's gauge resets when a fresh canister seats. All physical,
  so it takes a person off another job and makes noise.
- **Pacing target:** a fresh canister lasts a full crew of four about half a dive, roughly 15 minutes, so a
  dive has one or two swaps and silent running measurably shortens the clock.
- **Silent running** shuts the scrubber fans down late in the sequence; with the fans off the scrubber
  absorbs nothing and CO2 climbs, which is the clock on silence (see *Hiding*).

**CO2 effects on the crew.** Thresholds are real ppm values; the rates feeding them are tuned for pacing.

| Concentration | Real-world reference | In the game |
| --- | --- | --- |
| 0.04% (400 ppm) | fresh air | baseline |
| 0.5% (5,000 ppm) | 8-hour occupational limit | nothing yet |
| 0.7% (7,000 ppm) | submarine 90-day continuous limit | the "get a canister ready" line |
| 1.5% (15,000 ppm) | faster breathing, mild headache, drowsiness | first effects: brief, rare blur |
| 2.5% (25,000 ppm) | 1-hour emergency exposure limit | blur periods longer and more frequent; the edges of vision start to close in; movement slows and wanders |
| 3% (30,000 ppm) | headache, laboured breathing, impaired judgement | clearly impaired |
| 4% (40,000 ppm) | immediately dangerous to life (IDLH); dizziness, confusion | severe: most of the screen obscured, movement barely controllable |
| 7% and above | unconsciousness within minutes | incapacitation: the player drops (see *Collapse and rescue*) |

- **Vision blurs** in periods that fade in and out. Escalation raises their frequency and length.
- **Vision narrows** from the outside in; escalation obscures more of the screen.
- **Movement slows and goes erratic.** An impairment vector is added to the player's input, pushing their
  movement around drunkenly. Escalation makes it longer and swings it further from the intended direction.

**O2** is one big tank, drained by each crew member breathing; `o2_level` is its fraction. A tank lasts four
crew about 45 minutes, and there is no refill in a dive yet.

- **O2 empty:** once the tank is empty the cabin's own oxygen starts to fall. The crew get **the same
  impairment ladder as high CO2, only faster**. The simulation supplies the falling cabin-O2 value; the
  effects work implements the ladder.
- **Incapacitation and rescue:** a crew member who reaches the top of the ladder (7% CO2 and above, or
  cabin O2 run out) collapses. They are not out of the game for good: they can be **rescued** and recover once
  the air is fixed (new canisters, fans back on, or surfacing). See *Bad-air effects as built* below.
- **The sub is lost once every crew member is incapacitated**, through the dive's loss path
  (`DiveDirector.dive_lost`). A crew member who recovers before the last goes down prevents the loss.
- **Venting at the surface:** when the sub is surfaced (`SubController.surfaced`), CO2 vents automatically back
  to the 400 ppm baseline over about 30 seconds, whatever the fans are doing.

**Bad-air effects as built.** Effects are per player and seen only by that player. The host runs one
`ImpairmentModel` per player (`PlayerImpairment`, a child of the player) against the shared cabin air and
replicates the strength and the incapacitated flag to every peer. All tunables are in one Resource,
`ImpairmentParams` (`src/life_support/impairment_params.tres`); the values below are its shipped defaults.

- **The ladder.** An effect strength from 0 to 1 is interpolated linearly between points on the CO2 scale,
  so effects rise and fall smoothly:

  | CO2 | 1.5% | 2.5% | 3% | 4% | 7% |
  | --- | --- | --- | --- | --- | --- |
  | Strength | 0 | 0.35 | 0.55 | 0.85 | 1.0 |

  Below 1.5% there is nothing; above 7% it stays at 1.
- **What strength drives.** *Blur* (`ImpairmentView`, a full-screen quad on the local camera, with no field-of-view
  change or lens distortion): periods that fade in and out, with the period shrinking from 40 s to 9 s and
  each period lengthening from 2 s to 7 s as strength goes 0 to 1; peak blur follows the strength. *Vignette*:
  narrows from the edges, starting at strength 0.2 (about 2.5%) and reaching 0.9 at full strength.
  *Movement* (`player.gd`): starting at strength 0.2, walking speed falls by up to 70% and a smooth wander is
  added to the input, swinging up to 0.8 of its magnitude. A player at a station keeps the visual effects, but
  station input is not scrambled. A dev toggle (F8) forces each level for tuning.
- **Low O2 maps onto the same ladder.** Once the tank is empty and cabin O2 falls, the deficit (1 minus cabin
  O2) is mapped linearly onto the ladder's CO2 axis: nothing up to a 2% deficit, the top of the ladder
  (equivalent 7%) at a 50% deficit. Strength is the larger of the CO2 and O2 sources, so low oxygen runs the
  same ladder faster than CO2 alone.
- **Collapse.** When the equivalent CO2 (the larger of real CO2 and the O2 equivalent) reaches **7%
  (70,000 ppm)**, the player drops: the camera falls to the floor and the body tilts flat, input is ignored,
  and they cannot move, interact or operate anything. They can still look about a little and speak on voice.
  Other players see the body down.
- **Rescue and hysteresis.** A fallen player recovers only when the equivalent CO2 is below **4% (40,000 ppm)**.
  The gap between 7% and 4% stops flicker. Recovery stands them up over a short animation and leaves a
  **lingering blur**, full strength at first and fading to nothing over 12 s. Rescue is by fixing the air: new
  canisters, fans back on, the breaker restored, or surfacing.
- **Loss.** `DiveDirector` reads each player's flag through `CrewIncapacitation`; the dive is lost
  (`dive_lost`) when every crew member is incapacitated, and not if one recovers first.

**Alarm lamps.** The station's lamps have three levels: off, steady, flashing. CO2 goes steady at 7,000 ppm
and flashes at 25,000 ppm. O2, as a fraction of the tank, goes steady at or below 0.25 and flashes at or
below 0.10 (placeholders until the simulation is tuned). Thresholds live in a `LifeSupportAlarmLevels` resource.

**Alarm chime.** The alarm sounds are a **quiet, distinct** chime: a gentle repeat while a lamp is steady and
a faster, more urgent one while it flashes. It is a shared sound type (`src/noise/sound_types/`), played and
heard, and a small noise source, so it has a small stealth cost. The station's two alarm lamps carry engraved
**CO2** and **O2** plates, made in the station's build script.

**Air volume.** The hull is about 10 m by 3.8 m by 3.0 m; after walls, bilge and equipment the free air is
roughly 40 m³, to be measured from the blockout. In that volume 1 kg of CO2 is about 1.3% (13,000 ppm),
and four resting crew with no scrubbing add about 0.2% per real hour, which is why the game's rates will
run far faster than life.

## Noise, stealth and sensing

Noise is the core system, and every other system feeds into it.

### Noise model

- **Sources:** voices, footsteps, engine speed, pumps, fans, controls moved quickly, repairs (welding is loudest), active sonar, and accidents like dropped tools or hull strikes.
- **A field of sound events.** Sources inside the sub still sum as intensity, and the sub emits that sum as a combined event about once a second at its position; one-offs (impacts) emit immediately. Each listener receives an event attenuated by distance and terrain, with an uncertain perceived position, and keeps fading memories of what it heard. The continuous gauges (one level for the sub, one for the ocean) are kept.
- **Engine noise is a function of speed through the water, not of throttle** (#1881). Motor intensity is the full-output noise times (|v| / 4.5 m/s)³, a curve calibrated to the old 4.5 m/s sub and continued above it, so any future change to a hull's top speed stays fair: the same speed is the same noise. Thrusters, ballast and the generator are not speed-based. Battery draw still follows throttle.
- **Sum intensity, not decibels.** Sources add as acoustic intensity (proportional to sound pressure squared). Decibels and raw pascals don't add directly. Convert the total back to a level for gauges and creatures.
- Creatures build suspicion from what they hear, which drives the escalation ladder (see Threats).
- **The mix tells the truth.** What the crew hears inside the sub matches what creatures hear outside.
- Optional: regular, rhythmic machine sounds are easier to pick out than irregular natural ones, which is how real passive sonar finds machinery.

### Noise gauge

Two needles: one for the sub's noise, one for the ocean's background noise. When the sub's needle is below the ocean's, the sub is masked. Every station gets a repeater gauge; there is no on-screen meter.

### Hiding

- **Masking:** vents, currents, whale calls and rockslides, natural or triggered. Noise works both ways: it hides you and blinds your sonar.
- **Bottom and walls:** hugging the seafloor or a cliff face hides the sub from sonar; open water exposes it.
- **Thermocline (candidate):** temperature layers bend sound, so a sub can hide below one. It can act as a quiet boundary between depth zones.
- **Silent running:** systems shut down in stages, breaker by breaker on the electrical panel (see *Power and electrics*). Turning the generator off and running on the battery is the first step. The scrubber fans are among the last to go; without them, CO2 builds up, so silence has a clock.

### Sonar

This is the highest-risk system. Prototype several versions.

- **Terrain is always known** from the expedition ship's pre-dive survey and shown at the charts station or pin-table. Sonar adds what moves: creatures, vents and objectives.
- **Passive (default)** is a listening job. The operator hears directional audio in their headphones and turns the hydrophone to locate sounds. It is vague and silent, and only the operator hears it.
- **Pointing the hydrophone:** a desk trackball on the sonar console, rolled sideways to swing the bearing (decided in #349; the earlier handwheel felt clunky against the modern sub). The handwheel assets stay in the repo.
- **Bearing display:** the sonar station's main bezel shows a non-interactive heading-up hologram of the chart with a cone on the current hydrophone bearing and fading blobs where the operator has marked contacts. It is a memory aid for the operator, not a sonar picture.
- **Active** pings paint a 3D cloud of points that fades over a few seconds, similar to Scanner Sombre. It is clear but loud, and gives the sub away.
- **Wide or narrow:** a wide ping is blurry and announces you everywhere; a narrow beam is sharper and quieter but shows only a slice.
- **Display options:** a phosphor point cloud, or a mechanical pin-table that rises into the shape of the terrain.

### Lights

- White light shows more but draws visual hunters.
- Red light shows less but is invisible to most deep-sea animals. That holds in the real ocean: most deep-sea animals see only blue-green, which is why research cameras use dim red light ([NOAA Ocean Explorer](https://oceanexplorer.noaa.gov/?p=5896)).
- A twist for later: a creature that sees red, like the real stoplight loosejaw ([WHOI](https://www.whoi.edu/?p=606840)).

## Threats

Keep the roster small: a few carefully designed creatures, each needing a different response. A crowded ocean kills the tension.

### Tiers

| Tier | Example | Dangerous to | Response |
| --- | --- | --- | --- |
| Apex | The big monster | Everything | Hide or run; contact means the sub is lost |
| Sub-threat | Smaller monsters | The sub (survives a few hits); fatal to divers | Dodge, distract, hide |
| Mid | A squid about 10 ft long | Divers | Survivable if warned and equipped; drive it off or escape |
| Nuisance | Cat-sized isopods, small squid | Divers | Shoo off with a knife, spear or light |

**Fightable tiers** (Tristan, 2026-12-01, #1915): the nuisance and mid tiers can be fought off with the crew's tools; the sub-threat tier can be deterred or dodged; the apex is untouchable. Tools and combat are a design thread of their own.

### Creatures and the sub

Every free-swimming creature reacts to the sub the same way, whatever its tier (#1849). The reaction is separate from the escalation ladder below, which covers what a hunter does about noise.

- **Flee is the default.** Inside a trigger radius around the sub's hull, the creature turns away and speeds up. It resumes its normal pattern once it is clear. A school flees as a school.
- **Curious is the exception.** The creature approaches to a stand-off distance, holds there for a few seconds, then loses interest and leaves. If the sub closes on it faster than a set speed, it flees instead. **Sharks are curious.**
- **The tuning Resource is the switch.** One `AvoidanceTuning` per species holds the mode (flee or curious), trigger radius, flee speed and push, body radius, stand-off distance, approach speed, hold time and the give-up closing speed. Changing a species is a Resource edit, not code.
- **The sub pushes creatures out of its hull.** The hull is a capsule, and each creature is a sphere sized to its body, so its padding is the body radius. A creature inside the padded hull is moved to the nearest point outside it, within a frame or two. This covers swimmers, schools and floor crawlers. Floor crawlers (octopus and the like) only push out or take a short flee. Ground walkers (hermit crabs, isopods) are kept out of the hull by the ground creature guard.
- **The rule is one way.** The sub is never pushed by a creature and never stops for one. Avoidance only reads the sub's pose and velocity and writes to the creature.
- **Cheap and shared.** The host simulates it, so every crew member sees the same thing. Each creature does one distance check against the sub, and the hull is tested only when the sub is near. There is no physics between creatures.

### The apex monster

- Huge, blind, and hunts by sound; the original concept describes something like a coelacanth. It dwarfs the sub.
- Contact means the sub is lost. Near misses still send pressure waves that start leaks and knock things loose.
  - *Development note:* leaks are a final-game feature and are off by default in development builds; F6 turns every source (spontaneous, hull strike, near miss) on. The shipped behaviour above is unchanged.
- It is felt before it is heard: low rumble, rattling fixtures, the hull flexing as it passes.

### Escalation ladder

Each step must be audible or felt, so death is never unannounced.

1. **Unaware:** distant calls, faint sonar traces.
2. **Curious:** drifts toward noise it heard (the loudest recent memory, not a live read of the sub).
3. **Hunting:** searches where it last heard the sub.
4. **Committed:** charges; this is the last window to break contact.
5. **Contact:** the sub is lost.

**Suspicion decays in tiers, much faster than a real predator's would.** The aim is a monster that never feels like a constant existential threat.

- **Aroused (Hunting, Committed)** is transient. It drops back about 30 seconds after the last conclusive signal.
- **Heightened patrol** sits between Unaware and Curious. The monster moves faster around the map, not necessarily toward the sub, and takes about one to two minutes to settle.
- Decay is non-linear: fast from aroused down to patrol, slow from patrol down to calm.

### Senses

Draw on real deep-sea biology. Hunters can track sound (the apex), light, vibration through a lateral-line sense, or active echolocation. Against echolocators, the counter is to sit on the bottom or hide in clutter, under a thermocline, or near a masking source. The rift explains the variety: one site might hold a single apex, another a pack of smaller hunters.

### Knowing the enemy

- **Briefing:** the map table lists likely threats from Raindrop's sensors, without certainty.
- **Field guide:** photographing or recording a creature adds its senses and behavior to a shared guide. Knowledge is a form of progression.
- **Tells during the dive:** each creature has a distinct sound and sonar signature that a skilled ear learns to recognize.

### Inside facilities

Use marine creatures in flooded stations and amphibious ones in dry stations. The station itself, with flooding, failing pressure and dead systems, is the main hazard. Infected human crew were considered but are not favored.

## Dives and objectives

### Maps

- **Wide sites, deep range.** Each dive is a generated site about 1.7 x 2.75 km (the golden ratio) spanning a preset depth range, currently ground from 60 m to about 500 m down (the preset floor is 520 m, so the deepest point of a viable map lands at 500 m ± 30 m; the lowest stations sit in 405 m to 520 m, the mid-deep group in 270 m to 410 m), apart from one to three **shallow banks** whose flat tops lie between 5 m and 50 m below the surface. The map is wider than it is deep in plan, and deep in range: the vertical spaces are **chasms, pits and terraces**, with shelves, plains, seamounts and channels between them.
- **Map size follows difficulty** (Tristan, 2026-12-01, #1915): sites are smaller and denser at the easy end, with the first job close to the start, and larger at the hard end; if that does not play well, maps freeze at one consistent scale.
- **The start is over the shallowest ground,** so the seabed appears soon after the descent begins and dives start fast. The start is always outside the apex's territory.
- **The apex keeps to a territory of deep ground.** Its territory is seeded in the deepest ground and is one body of deep water, flooded upward through a minimum passage width (no gully narrower than that counts) until its pool holds a set share of the map's water volume. A map whose pool falls short of the minimum volume share fails the late gate. Past its edge the apex loses interest quickly, a behavioural edge rather than a wall, so the crew chooses when to enter the threat. Most stations lie inside the territory.
- Deeper ground brings more pressure, breakdowns, danger and reward. The deeper the crew works, the longer and riskier the climb back out.
- Stations sit on levelled pads at depths that suit them, spread across the site, with no outlier.
- Descent and ascent are played, never cutscenes. Open water exposes the sub; walls and the bottom give cover. The ascent is where desperate escapes happen.
- Every dive is a new site from a seed; every peer builds the same map from it.
- The dive ends when the sub surfaces and the ship recovers it.

### Objective types

| Where | Examples |
| --- | --- |
| From the sub | Photos, scans, sensor readings, finding a wreck, placing a sensor or drone, tracking or capturing a creature |
| Open water (diver) | Repairing cables, pipes and sensor arrays; retrieving an object; freeing a fouled propeller; fixing hull damage from outside; attaching a lift line |
| Inside a facility | Docking, then restoring power, pumping out flooding, pulling a data spool, replacing parts, or rescuing a crew |

### Structure

- A **main objective of 1–3 steps** plus optional side objectives, as in Helldivers 2.
- Chains combine places: find and fix a power cable, then dock, then pull the data.
- **The final step is loud or bright.** Pumps start, generators kick on, lights flood out, winches haul. Each dive builds to a moment the crew has to plan around.
- Side objectives can serve the main one. Restore a deterrent buoy first, and it covers you for the rest.
- **Gear decides what's possible.** A dive can list more objectives than a loadout can complete (a capture net, a drone clamp). The game warns but never blocks, and rewards each completed objective.
- Rescued survivors and salvage add weight, so bringing things back competes with getting back. A survivor aboard also breathes: more O2 used and more CO2 made.
- **Moving survivors** (Tristan, 2026-11-30, #904, #1825): interacting with a **conscious** survivor tells them to **follow** you; interacting again tells them to **wait**. An **unconscious** survivor, or a body, must be **carried**: interacting picks them up, and the carrier moves much more slowly.
- **Every human has a breathing node** (Tristan, 2026-12-01, #1825): every player and survivor tracks the air supply they are breathing from (their suit's tank, the sub's cabin, or a facility zone) and estimates, from that supply's O2 and its **net** O2 rate (consumption minus production), how long until they pass out and how long after that until they die. Where O2 is produced as fast as it is used or faster, both times are infinite.
- **The survivors' air clock** (#905): a survivor's clock is their breathing node's estimate, in two phases: first until they **pass out**, then until they **die**. Survivors can die, and recover from passing out once their air is good again. The map draws each survivor's clock **beside the survivor** as a **digital countdown** of the current phase with a small two-bar gauge (**green** conscious time left, **red** unconscious time left); it **never** draws an infinite clock, and clocks that fall close together are pushed apart to sit side by side, never overlapping. Merging a crowd of clocks into concentric rings is a later idea (#1860).
- **Remains** (#1825): a survivor who dies leaves a body that can be carried like an unconscious survivor; bringing remains home pays **a quarter** of a live survivor.
- **Where they sit** (#906; Tristan, 2026-12-01): **two fold-down jump seats flanking the hatch** on the forward face of the aft bulkhead in midships, low and folding flush; anyone beyond that sits on the deck in the aisle, in the crew's way. Built (#2118): the seats are `jump_seat_port` and `jump_seat_starboard` in the interior program (x ±0.62, clear of the 0.75 m hatch and the suit lockers); `SurvivorSeating` puts the living in the seats first (hinge deployed when occupied, folded when empty), then in four tuned aisle slots (`survivor_seating_tuning.tres`), bodies after the living and never in a seat. Aisle occupants are solid; seated ones are not.
- Survivors make **no noise** for now (#907); whether they should is a later design question (#1827).

### Mission types

Draft (#1986, #2265 rounds 24 to 48). There are **23 mission types in five classes**. Each entry gives the steps, then the tools by star ("Tool modules" explains stars). The **gate** says who can do the job: **C** crew only, **M** module only, **E** either.

**Shared rules**

- **Wobbly, then crisp.** Getting into position is the hands-on part and is forgiving. The action itself is crisp: it happens or it does not, and once done it stays done. A placed thing **locks down visibly** (legs fold out, bolts drive in, clamps snap on) and is then fixed in space.
- **Mistakes cost time, never the job.** A poor weld is gone over again; a missed shot is taken again; a cable run is wound back and relaid. The exceptions are stated: a sheared valve stem fails valve operation.
- **Two grades, clean and rough.** Where quality matters it has two grades only, and rough pays less: a scraped target, a leaning pile, a broken core, an unhealthy specimen, a foamed crack, a vented blast.
- **The cheap route pays less.** Where a quick, quiet method and a proper one both work (foam against a weld), both complete the job and the proper one pays the full rate.
- **Size ladders.** Many jobs come in three sizes: a diver handles the small by hand, the middle is slow by hand and makes the case for a module, and the large requires a module. **A requirement is always stated when the job is offered.**
- **The job says what to expect before the dive,** in enough detail to choose a loadout (kinds of damage, sizes, variants), so nobody arrives with the wrong tool.
- **Mission cargo is supplied by the job** (pods, plates, piles, beacons, cable), never bought. It costs weight and space, and comes with **one spare** where an item can be lost.
- **Tolerances are generous:** about 80 to 90% is enough (a survey completes at 80%, ends brought "close enough" can be joined).
- **A bigger job is not a lesser tool.** Some instances chain two jobs (clear, then lift; dig, then repair). No single tool does all of it, and each tool keeps its stars for its own part.
- **Feedback is in the world:** lamps on the thing being worked, the tool's status strip, the map table. No HUD.

**Salvage**

- **Salvage lift** (E). Raise a load too heavy to carry. Steps: check it is free; rig it; raise it. **Done when the lift is proven:** the load is 50 m above where it lay and still rising at 0.1 m/s or more; a surface crew collects it. A lift does not fail once started. Tools: lift-bag rig ★★★ (lowers its own anchor, one very large bag filled from the sub down about 50 m of hose); tow winch ★★ (the sub carries the load all the way to the surface); dredge pump ★ (frees a half-buried load). Hand: lift bags ★★ (small, self-inflating, several needed), flotation bag ★.
- **Wreck flotation** (C). Float a wreck from inside. Steps: find a way in; carry the bag in; place it in the marked compartment; open the valve and get clear. Done by the lift-proven rule. Tool: hydrogen flotation bag ★★★ (hand). **The hydrogen ignites only if someone uses a flame or an arc near a filling or filled bag**: never at random. A diver still inside when it lifts rides up with it and must get back down: danger, not death.
- **Recovery** (E). Bring back a lost object. Phases: **find, free, attach, bring back**; a tool's stars here are how many phases it covers, and **no tool reaches ★★★**: combining tools is the job's identity. Tools: manipulator arm ★★, grapnel ★★, lift-bag rig ★, cutting arm ★, side-scan ★, dredge pump ★. Hand: sonar and scanner ★★, torch ★, lift bags and net ★.
- **Debris clearing** (E). Empty a clearance zone (a hatch, an intake) of a pile of pieces, top down; **pinned** pieces rest on others by a fixed list and cannot move first. Pulling a support out of order causes a scripted collapse (a diver caught in it is hurt, not killed). Tools: cutting arm ★★★, manipulator arm ★★, grapnel ★★, tow winch ★. Hand: torch ★★, multitool ★.
- **Towing** (M). Move something across the map to a drop zone. **What gets towed is what it is reasonable to tow:** things near neutral buoyancy (they hang off the sub; any route) and things on runners (dragged; **the job guarantees a ground route**, never a chasm). The line never breaks: pulled too hard it slips off and is hooked up again. Tools: tow winch ★★★, grapnel ★.

**Science**

- **Sampling** (E). Each job names one variant. **Core:** drill to depth, snap, catch, pull up (coring drill ★★★; hand drill ★★ for a short core). **Plume:** hold the sub inside a hot, buffeting plume while the probe fills; drifting out only pauses it (probe ★★★; sample kit ★★ at the cooler edge). **Vent:** push the probe into the throat and pull out before it overheats; the reading resumes where it stopped (probe ★★★ only).
- **Specimen capture** (E). Find the animal, close in quietly, net it, reel it in to the **hull specimen box**. Tools: net and tag launcher ★★★; hand net ★★ for small, slow animals. Large animals need the launcher.
- **Flora harvest** (E). Bring back living specimens. **Containment follows the carrier:** a diver puts a small specimen in a hand canister; the arm carries a large one to the specimen box on the hull. **Freshness:** the cut sets the starting points (knife roughest, cutting arm cleaner), they decay until the specimen is contained and slowly after, and below a threshold it turns from healthy to unhealthy. Tools: manipulator arm ★ (required for large specimens), cutting arm ★. Hand: sample kit ★★.
- **Seabed survey** (M). Fly lanes over a marked box until 80% is covered; more pays more. A centre line in track and height has a generous band of full coverage; outside it the strip narrows gradually. The area's shape varies from job to job and is small enough to cover in a few snaking passes. The area, the route and the gaps are on the map, and the sled's control unit has its own map screen that shows the operator where the sub needs to be and whether it is there. How this plays is open (#2420): slow, precise piloting for a long time risks feeling like a chore. Tools: side-scan sled ★★★ (active sonar: long, loud, predictable), camera boom ★★ (silent, strobes, many more lanes).
- **Photography** (E). A plain shot list; each shot is accepted or not, and an indicator on the camera lights when the view would satisfy an open shot. Pay follows how hard the shot is to get, not how good it looks. Living subjects are the advanced tier. Tools: camera boom ★★★. Hand: camera ★★.

**Infrastructure**

- **Sensor deployment** (E). Plant pods in target circles about 10 m across, one per zone; a job's zones are clustered or scattered. Pick firm, level ground; a lamp shows a valid position; one button locks the pod down, and its **self-test ping is loud**. Tools: deployment cradle ★★★; manipulator arm ★★ (the lamp is read on the wrist feed; a diver presses the button). Divers can carry pods by hand. Past suit rating only the cradle can do it. Pods are self-contained; a wired pod is a noted variant.
- **Beacon placement** (M). The beacon travels as a 1.5 m canister and **raises its own mast to 4–5 m** once locked down, wired and switched on. It is always wired, by a field-cable lead. Tools: deployment cradle ★★★ (required), pile driver ★ (soft ground), cable reel ★ (lays the lead; a diver can drag it instead).
- **Cable laying** (M). Plug in at one junction, lay the run, plug in at the other, test. The pilot matches speed to payout; loops waste cable and tension slows the sub. The reel carries 50% over the direct distance and **winds back in**, so a bad run is relaid. Tool: cable reel ★★★.
- **Cable repair** (E). Find the break, trim, bring the ends together in a splice cradle, join, test. See "Unmanned infrastructure" for the indicator colours that show the break, cable weight by gauge and live lines. Tools: welding arm ★★, manipulator arm ★ (required for hub cable), cable reel ★ (winds an end in; not hub cable). Hand: splice kit ★★★ (the cradle and its tools in one kit; the welder is separate).
- **Structure repair** (E). Damage is a **crack**, a **breach** (needs a plate) or a **broken member**. **Foam** fixes cracks and small holes, fast and quiet, at the lower rate; **a weld** fixes anything at the full rate, loudly and brightly. Damage that needs a plate is never foam-able, and that is readable at a glance (a thin weep of bubbles against an open hole). Welding is forgiving: a seam in segments, each done or not. The offer lists the damage and is marked foam-only possible or welder required. Tools: welding arm ★★★ (places plates with a magnetic head), foam injector ★★. Hand: welding torch ★★.
- **Anchoring** (M). Drive piles at three to six marked points. A pile never fails and is never pulled out: it starts with the lean of the parked sub, the operator trims it, and an uncorrected lean ends rough. Ground only changes the speed. The loudest sustained job. Tools: pile driver ★★★, blast drill ★ (pre-drills rock).

**Industry**

- **Harvester fleet upkeep** (C). The crew are maintainers, not operators: keep four to six autonomous harvesters running until a quota is met. A lamp on each shows green, amber or red; **an amber machine takes a quick fix, a red one a longer one**. Faults: jammed intake, thrown track, bogged down, tripped breaker. It cannot fail (breakdowns are capped), and the field is loud by default, which masks the crew and whatever is approaching. Tools: multitool ★★ (hand), torque socket ★, tow winch ★.
- **Pipeline inspection** (E). Find and log every fault on a line; repair is extra. Faults are **obvious to the eye** (a plume); each is logged by a reading taken at it. Sparse collars are optional readouts giving the faults still unlogged and the way to the nearest. One required reading at the far terminal closes the job. The number of faults is hidden but capped. Tools: sampling probe ★★, side-scan ★, and for optional sealing foam injector ★, welding arm ★, torque socket ★ (closes isolation valves, at the foam rate). Hand: scanner ★★.
- **Valve operation** (M). Turn big seabed valves at a **valve face**: a vertical face with a static flow diagram, interface points around it labelled by line and valve (A1, B2), and a steel landing pad with a lock point in front. Every valve is in reach once parked. Seized valves must be broken loose; closing too fast causes a surge a beat later. **A sheared stem fails the job.** Tools: torque socket ★★★; manipulator arm ★ (a diver works a clutch wrench on the hand, looking up at the face's gauges). Concept art: `assets/models/concepts/infrastructure/valve_face/concept/`.
- **Excavation** (M). Expose a buried target, layer by layer, without scraping it. Sometimes the first half of a bigger job. Tools: dredge pump ★★★, water jet ★★ (fast, blind, a bigger plume), blast drill ★ (a cratering charge, or breaking a hard cap).

**Hazard**

- **Infestation clearing** (E). Drive creatures off a site, not kill them; done when the site has stayed clear for a hold time. Tools: sonic repeller ★★★ (its last stretch is loud and may draw the apex at deep sites; the sonar operator hears answering calls coming closer, so the risk is readable), water jet ★. Hand: stun prod ★.
- **Nest collapse** (E). Drill into a spawning site, charge it and blast it shut. Drilling stirs the nest, and the sub sits still while it does. A plugged hole gives a clean collapse, an unplugged one a rough one; a diver can plug with patch foam. Tools: blast drill ★★★, coring drill ★★ (a diver places the charge), pile driver ★ (a diver places an explosive pile and sets its fuse). Hand: drill ★ with charges.
- **Creature tagging** (E). Find a dangerous animal, hold in range while the solution builds, tag it. It then shows on the map for the rest of the dive. A miss may bring it at the sub: danger, not failure. Tools: net and tag launcher ★★★. Hand: spear gun ★★, tag pole ★★.
- **Site defence** (E). Hold creatures off while something runs to completion. One that reaches the machine pauses it; damage makes the result rough. Also a modifier on any other job. Tools: sonic repeller ★★, water jet ★. Hand: spear gun ★★, stun prod ★★, sonar ★.

**Ideas noted for later:** jobs where the crew sets a landing pad and something large arrives from the surface (#2349); a supply depot of emergency stock (#2350).

### Dive size and the point budget

Every dive has a **point budget**, and every piece of work in it costs points. The budget sets how much there is to do; the costs keep different kinds of work comparable. It is a tuning surface (a dive that feels like too much work gets a smaller budget, not a redesign) and the basis for generating dives and their objectives procedurally while keeping the workload consistent.

- **Dive sizes** (placeholders): light about 50 points, medium about 100, large about 200.
- **Costs** (placeholders, to tune in play):

| Work | Points |
| --- | --- |
| Scan one place from the sub | 10 |
| Survey a large area with the multibeam | 20 |
| Repair a sensor station (diver out, fix, retrieve, back aboard) | 30–35 |
| Restore a facility's power | 15 |
| Recover a flooded facility | 20–25 |
| Retrieve a data coil | 10–15 |
| Set demolition charges | 30 |
| Rescue crew | 40 |

- A facility's state is part of the budget, not a fixed script: power may already be on, the air may be fine, the place may be dry. Each problem the crew must solve is a line item.
- **The budget buys work, not infrastructure** (Tristan, 2026-11-29). A site costs nothing for being there; only the jobs at it cost points. How many sites a map holds is a separate site-density setting.
- **Help sites have their own budget** (Tristan, 2026-11-29). Sites that help once restored (air depot, deterrent pylon, sensor array) create no work, so they sit outside the work budget and are bought from a separate **help budget**, set by difficulty.
- **Size and difficulty vary independently** (#910, Tristan, 2026-11-29). **Size** is the amount of work: the work budget. **Difficulty** is where and how hard that work is: the stations' depth distribution (how deep the work sits: deeper ground is darker, more pressured and further from the way out), the **territory share** (the share of stations the apex's territory must contain, easy about 20% to hard about 80%, which only works when the stations' depths overlap the territory), the help budget, and the apex's aggressiveness (with mid-sized threats later).
- Junctions and cables are part of every dive's landscape and are laid out from the placed sites; the budget only buys work at a junction (a breaker, a splice), never the junction itself.
- Choosing a dive's sites and work from a seed is the composition stage of the dive map constructor (#981): #1028. Implementing the budget and generated dives: #850.

**The composition stage** (`DiveComposer`, `src/dive/`; #1028) turns a request into the dive's sites and the work at each. It has three separate controls, each a Resource:

- **Work budget** (dive size, `WorkCostTable`): the points of work the crew must do. Only jobs cost points.
- **Help budget** (difficulty, `DifficultyProfile`): points for help sites, bought apart from the work budget.
- **Site density** (`SiteDensity`): a range for the total number of sites on the map; the composition sub-seed picks the count within it.

The **site catalogue** (`SiteCatalogue`) holds one `SiteType` per kind of site: ground needs (footprint radius, maximum pad relief, depth range, feature attractors), its work options, state flags with weights, its help cost (if it is a help site), and a count limit per dive. The difficulty profile adds the depth distribution (mean and spread), the territory share (passed to the terrain gate unchanged) and the help budget.

Composition runs six stages, all drawn from one sub-seed:

1. **Main objective.** A site type that can offer a main-capable option whose chain (prerequisites first) is one to three steps and fits the work budget; its instance rolls its states.
2. **Side work.** Repeatedly add work at a site already in the dive or open a new site and take work there, until nothing fits the work budget. A set state flag turns its problem options into line items. A reuse bias (default 0.6) is the chance each step stays at an existing site, so work gathers at fewer sites. A new site that gets no work is not kept.
3. **Help.** Help sites are added at their help cost until none fits the help budget. They carry no work.
4. **Density.** Sites with nothing to do are added, within count limits, until the map holds the density count. If work and help already exceed it none are added; work and help are never cut to meet density.
5. **Depths.** Each site gets a depth drawn from the difficulty's distribution, clamped to its type's range, with a depth band around it.
6. **Output.** A **site list** for the terrain, one entry per instance (id, type, depth and band, footprint, maximum relief, attractors), each marked required (the main objective's sites), work, help or empty; and the **dive plan** (`DivePlan`): the work per instance in order with costs, the budget and leftover, how many steps are the main objective, and the help sites with their costs.

**Determinism.** Everything derives from the composition sub-seed (which is distinct from the terrain's), the request and the catalogue, so the same inputs give the same dive on every peer. Nothing is synced, and tests check a digest of the output.

**Recomposition.** The constructor may ask for the plan again with instance ids to drop, the sites the map could not place. Composition removes them with their work or help, then refills the freed work and help budget from a seed derived from the sub-seed and the dropped ids. Empty sites are dropped first. A dropped site's type is not added again in the same recomposition. Density is not refilled. A required site is never dropped: asking for one fails, and the constructor takes a new terrain seed instead.

### Diving outside the sub

- The diver talks only over the suit radio, is the most exposed crew member, and depends on the sonar operator for warnings.
- Radio signal degrades with distance and walls, worst inside facilities.
- Emergencies can force a dive, not just objectives.
- **Two ways out of the sub** (#843): the **dorsal hatch** in the conning tower (the surface hatch, and the hatch that mates to a station's docking collar; passengers who aren't divers use it) and the **lock-out trunk** in the midships floor (the diver's way out underwater: seal the top hatch, flood, open to the sea). Both are built. The **dorsal hatch** (M18.10) is dry-only, not an airlock: it opens by hand (a wheel on the port wall) only when the sub is at the surface or mated to a collar, refuses underwater, and closes itself with the alarm chime if the sub dives while it is open; the crew climb a ladder up the tower shaft through the roof. The **lock-out trunk** is the only way out while submerged, and also operated by hand.
- **Dive suits** (Tristan, 2026-11-30; #897, #898, #899, #1824): **four**, one per crew member, kept in **suit lockers beside the lock-out trunk**, along the port hull astern of the map table (overhead lockers along the top of the hull, like an airliner's luggage bins, if they do not fit there). Suiting up and down is an interaction at the locker. A suit carries its own tank; hung back in its locker it **refills quickly from the sub's O2**, so every dive costs the sub air. Facilities keep their own dive lockers by the airlock.
- **The suit's look** (Tristan, 2026-12-01, #1889): the standard suit is a modern **slim hybrid**, a rigid chest plate and helmet over slimmer articulated limbs, close to human proportions, in matte grey with safety-orange straps, a compact backpack with two pneumatic thruster nozzles, and heavy boots. Each crew member wears a **colour band** on the upper arms and a **crew number** on chest, shoulder and helmet. A bulky **full hard suit** is a later deep-dive upgrade (#1905). Concept art: `assets/models/concepts/equipment/{dive_suit,hard_suit}/concept/`.
- **Moving outside** (#1889, #1890): heavy boots keep a diver planted on the seabed; short **pneumatic bursts** from the backpack, upward or forward, each spend suit air. The feel is tuned in the suit lab before the suit is modelled.
- **Inside the helmet** (#1826): there is no air clock aboard the sub; the sub's air is read on its gauges, and nothing is shown without a suit. In a suit, the helmet is **fixed to the view**: it frames the edges of the screen and moves exactly with the look, with no looking around inside it. A **helmet display** on the inside of the glass shows the suit tank's **O2** (no CO2: exhaled gas is vented) and a **small map** close to the pilot's hologram in content and behaviour, centred on the diver, showing the sub, sites, the network, and the objective with its indicator (including a rescue's survivor clock). There is room for more metrics later. This display is the **sanctioned in-world-screen exception to the no-HUD convention**, and the only one fixed to the view. Later, an effect will make the glass layer between the eye and the water read as glass.
- **Suit radio** (#900): muffled and tinny, degrading with distance and walls (see the voice treatments). Not yet implemented: there is no voice playback (#1828).

## Facilities

Raindrop's facilities are the places the crew docks with and goes inside. They follow **form follows function**: decide what a facility is for and who lived there, then build something plausible for that role (pillar 7).

### Classes

Facilities are told apart mainly by the crew they were built for. Each class has its own feel; all share the core systems below.

| Class | Crew | Examples |
| --- | --- | --- |
| Unmanned | 0 | Sensor array, automated lab, drone bay |
| Outpost | about 2 | A small manned post |
| Research station | 4–10 | The first facility to build: Raindrop's regional research and operations hub |
| Hub | 30–40 | Large; several power plants or one big one, a larger layout |

### Shared systems

- **Power** comes from a reactor in its own building, set apart from the habitat because it is nuclear. In a manned station a tunnel connects them; elsewhere, or when the tunnel has collapsed, the crew goes out through the water to it, following the power line. The plant is never hidden: it is separate, not a puzzle.
- **Life support** is its own sealed space beside maintenance. It cleans and replenishes the air.
- **Bilge pumps** keep water out, started from maintenance. Recovering a flooded station takes three steps: isolate the breach, pump, and re-pressurise from the station's gas stores through life support (water pumped out must be replaced with gas).
- **Communications** run over a hard line, usually up to a surface buoy with an antenna. The comms room doubles as the station's administration.
- **The dock** (#842). Deep stations are kept at surface pressure, so they use **closed docks**: a docking collar the sub's dorsal hatch mates to, then an airlock. **Open docks** (a moon pool the sub surfaces into) are a later option for particularly large stations, where crews refit vessels.

### The shape of a facility mission

1. Arrive and dock (or, for an unmanned site, work from outside).
2. Fix what stands between the crew and the objective, as the budget dictates: restore power (the station lights up as it spins up), recover flooding, restore the air. Until the air is breathable, the crew works in dive suits: narrower view, slower movement.
3. The objective: retrieve data coils (from the science lab, the comms room), restore communications and test them, rescue survivors and carry them aboard, or decommission the station (shut down the reactor, set charges, get clear, blow it).
4. Get back to the sub and out.

Thoughts on facility missions collect in #854; the variants have draft concepts (suits indoors #845, flooding #846, survivors #847, decommissioning #848, the power restart #849). Variants come from the station's state and the objective: a routine restart of a hibernated station, a lost-contact investigation, a rescue against a survivor's air supply, a demolition. The crew always knows the shape (a structure, a way in, air to be won, something to fetch) and never quite knows the state.

Decommissioning (#848) uses **carried charges**: the crew shuts down the reactor, carries charges to each charge point and arms them, then leaves before the fuse runs out. Charges cannot arm while the reactor is on; disarming one, or aborting the countdown, fails the objective. A self-destruct variant (a console that arms everything at once) is a possible later arc. The host-side state machine is `DemolitionObjective` (`src/objective/demolition_objective.gd`).

### The research station

A crew of about ten, lately; contact has been lost. Rooms, by what people do there:

| Need | Rooms |
| --- | --- |
| Arrive | Docking collar and airlock; dive locker; a lock-out to the sea |
| Work | Science lab (the largest room); comms and admin; maintenance workshop with the bilge controls |
| Keep alive | Life support, sealed, beside maintenance; the tunnel to the reactor building |
| Live | Commons (shared galley, mess, games); two shift dorms; washroom; medical bay; stores |
| Hooks | An emergency refuge where survivors would hole up; the station chief's office in admin |

The floorplan (#853) is laid out for play first: routes, loops and dead ends, doors that stay shut without power, room for a suited diver and for carrying a survivor, watertight zones for flooding, and where objectives sit. The exterior wraps the plan, and is far bigger than the rooms: thick walls, a plinth, a plant tier cantilevered toward the chasm on splayed struts, buttress fins, a comms mast. The docking arm hangs out over the drop, and the sub docks beneath it. The look follows the style board, and the locked concept art (painted over the greybox built from the floorplan) is in `assets/models/concepts/infrastructure/research_hub/concept/`. The floorplan, its checker and the greybox are in `assets/models/facilities/research_station/` and `tools/facility_plan/`.

### Unmanned infrastructure

Draft (#927). Machines people visit, not places people live: the commonest sites in a dive, and the loneliest. No galley, no bunks, no air inside by default. Everything is built for the crews who come to maintain it: service hatches and panels at a diver's working height, grab rails, mooring points for the sub, work lights, clear labels. Power comes down a cable from a larger station or from a small sealed source on site, so "the power's out" means a cut line to follow or a dead cell to swap. Comms go by cable to a surface buoy, or through a nearby station. The look is the style board's concrete and ribs at a smaller scale: single heavy monoliths, plinths and ribbed housings, little glass, amber running lights and a red beacon, a lone object in the dark. Some sites (the automated lab, the drone bay) may have a small dry interior one or two crew can enter. Sites are not tied to particular terrain: each is laid out in its own frame and declares the flat pad it needs, and a dive places it wherever one fits, at the edge of a chasm or not (Tristan, 2026-11-28). The sensor array's layout is `assets/models/facilities/sensor_array/program.yaml`, checked and drawn by `cadkit site`; its locked concept art is in `assets/models/concepts/infrastructure/sensor_array/concept/`.

| Site | What it is for | The crew's work there | Restored, it helps by |
| --- | --- | --- | --- |
| **Sensor array** (built first) | Listening and measuring: a central node and a field of sensor posts joined by cable | Scan it; a diver swaps a sensor pod, splices a cut cable or resets the node; pull its data coil | Feeding contacts to the sub |
| **Junction** | Where power and data cables meet and branch: a vault on the seabed, in three sizes | Follow a dead line to its break and splice it; reset or replace a junction breaker (how a station's power is restored from outside) | Powering whatever is downstream |
| **Deterrent pylon** | Mimics the apex's call, which drives lesser predators off | Swap its cell, reset and arm it; switch it on and off | Scattering mid-tier predators, or drawing the apex where the crew wants it |
| **Air depot** | Gas stores, battery charge and a small supply cache for visiting subs | Dock under its collar | Topping up O2, ballast air and the battery; a few scrubbers and decoys |
| **Drone bay** | A hangar for three autonomous survey drones, with the shared access cube behind it | Haul a lost drone home by hand, swap its battery, relaunch it; dry-space jobs in its chamber | Sweeps that reveal an area to the crew |
| **Automated lab** | A compact armoured wedge with six science module bays (three on each sloped face), a sample carousel, and the shared access cube beside it | Swap a science module, clear a jammed intake, collect samples by hand, reboot it | Data, and samples to carry home |

#### Restored sites help the crew

"Fixing things gives the crew power" (Setting and tone), and "when the network goes untended, things get worse". Restoring a site is an investment: it costs points, time and usually noise now, and pays back later in the dive. Principles:

- **Help touches what the crew feels most:** air, hearing, safety, knowing where things are. Never a number on a screen: it arrives through the sub's own instruments or the world (a contact on the sonar, a pulse you hear, a gauge that rises).
- **Help is never free.** Restoring is loud (the final step is loud or bright), help runs out (a cell drains, a creature wrecks the site), and taking help can expose the crew (sitting docked at a depot).
- **Help is partial.** A feed is delayed and coarse; a deterrent pushes some creatures away and annoys others. The crew still has to listen and decide.
- **Sites form a network.** Cables join them: restoring a junction can wake several sites downstream, and one dead cable explains why a whole area is dark. The crew reaches the network only by connecting to it at a junction ("The network", below); the map table then shows which sites are live.

How each site could help (to tune in play):

- **Sensor array:** once restored, for the rest of the dive, contacts within its range reach the map table as Raindrop marks while the sub is connected to its subnetwork ("The network"), a few seconds old and only roughly placed, and freeze when it disconnects: an extra pair of ears, which the sonar operator still has to confirm. Its pinger gives a fixed point to navigate by.
- **Deterrent pylon:** Raindrop's pylons work by mimicking the apex's call (Tristan, 2026-11-28). Lesser predators (the nuisance and mid tiers) flee what sounds like the big one and keep out of the radius, about 100 m; the apex comes to see what is calling in its territory. So the crew uses it two ways: to scatter mid-tier predators from an area they need to work in, or to draw the apex to the pylon and away from themselves. The call is a loud, rhythmic sound event every few seconds at the pylon (the noise model already makes such sounds easy for the apex to pick out), and it lifts the ocean's background near the pylon for a moment, masking the sub's own noise: a crew can time a loud job to the calls. **The crew controls it**: a diver swaps its cell, resets and arms it at the pylon; once armed and networked, it is switched on and off from the sub's **map table** while the sub is connected to the pylon's subnetwork ("The network"; Tristan, 2026-11-28, replacing an earlier coded acoustic command from the countermeasures station), so the crew decides when the apex is called and when it stops. Its help is temporary: the cell gives about 4 minutes of calling (a starting value, to tune in play), shown by a ring of lamps on the pylon going out one by one.
- **Air depot** (Tristan, 2026-11-28): a little underwater gas station. The sub docks under a collar on a gantry arm (closed dock, as at a station; no hoses for now, they would be hard to build) and takes on O2, ballast air and battery charge at a rate. **The valves are turned by hand:** docking alone fills nothing; a diver goes out through the lock-out trunk, swims to the valve house and opens the fill valves (and throws the charge switch) at its panel, watching the reserve gauges, then closes them again. Refuelling is a two-person job with someone outside, so the depot is how a deep dive buys more time (the sub otherwise refills only at powered stations). The transfer is loud (gas hiss, valve clanks) and the depot's work lights come on: the longer the top-up, the longer the crew sits still beside a lit structure. Up through the collar is a small dry transfer chamber with a locker of critical common supplies only: scrubber canisters, perhaps one or two decoys. Reserves are finite, about three times the sub's capacity, and read on the depot's own gauges, so a depot may be half-drained. A dead depot needs power (a junction cable or a cell) before it pumps.
- **Junction** (Tristan, 2026-11-28): powers the sites, lights and doors downstream; a station whose own plant is dead can be powered from outside. The network is a hierarchy in three sizes:
  - a **major hub junction**: 4 to 7 lines (its feed and six trunk glands; #1792), of heavy-gauge **hub** cable (about 18 cm across), feeding smaller junctions;
  - a **trunk junction**: four or more lines branching from a trunk toward an area, of **trunk** cable (about 11 cm across);
  - a **field junction**: two lines out to the sites themselves, of **field** cable (about 6 cm across).

  The three cable gauges, thinnest to heaviest, are field (about 6 cm), trunk (about 11 cm) and hub (about 18 cm); the table is `assets/network/cable_gauges.json`.

  Each is a low concrete vault half-sunk in the seabed, and each is a place to **connect to the network** ("The network": on hub and trunk junctions, a hard dock on the shared **access cube** a few metres in front of the vault, so the crew can still get out while docked; on field junctions, a diver's cable connection to a socket on the vault's side) with a **readout** of the subnetwork's available power and health, cables entering through heavy glands, one heavy hatch at a diver's working height over a bay of **breakers**, one per outgoing line, each with a status lamp, and a short marker mast with an amber strobe. A live junction **hums**, softly: ambience rather than a mechanic, and a satisfying change of state when a dead one comes back. Its breakers work like the sub's (reset when tripped, replace when blown) but are **physically big**: a scaled-up derivative of the sub's breaker module. A junction holds no spares, so replacing one means bringing it down from the sub: a mission in itself, and a heavy one, adding weight to the sub and slowing the diver who carries it.

  **Route markers** stand along every line, about every 50 m: small concrete posts about 1 m tall, each with a lamp. On a live line they glow **amber**; on a dead line, a dim **emergency red**, like emergency lights in a blackout, much fainter and harder to see than the amber but enough to follow the line in the dark. A break sparks; the markers turn red from the break onward. When a line is restored, its markers turn amber one by one toward the site it feeds.

  Lines and junctions are part of the landscape on every dive, mission or not: cables running across the seafloor break up the terrain and show the network the crew serves (layout: #1057). **Splicing a live line is the crew's choice** (Tristan, 2026-11-29, #1058): a diver may splice it live, faster but at the risk of a shock, or the crew first switches the line off at its live-side junction, slower and safe. **Only trunk and hub lines are ever live at a break, and only in the advanced form of a repair job; field lines are always safe to fix in place** (Tristan, 2026-12-09, #2265 round 28). **Cable weight follows gauge:** a diver drags field cable fairly easily, moves trunk cable only very slowly (the case for the manipulator arm), and cannot move hub cable at all, so a hub repair requires the arm and says so when the job is offered. **The route markers are indicators that show where a line is broken:** green on a stretch connected to the main network (the heavy lines off the map's edge), orange where it is powered but cut off from the main network, dim emergency red where it has neither; the break is where the colour changes. The three layouts are `assets/models/facilities/{field,trunk,hub}_junction/program.yaml`; the locked concept art is in `assets/models/concepts/infrastructure/junction/concept/`.
- **Drone bay** (Tristan, 2026-11-28): a ribbed concrete hangar on a plinth, open at the front, with **three cradles** on a charging spine, and behind them a **small dry chamber** entered through a diver's lock. The chamber holds the bay's control console, its breakers and a data coil reader, so the drone bay is also where **dry-space objectives** happen: resetting computers, recovering data coils, replacing breakers, jobs that cannot be done in the water.
  - **Usually only one drone is home.** The others are missing or out on patrol; the crew works with the one that is there. A lost drone lies dead or stuck somewhere within a few hundred metres, its beacon pinging faintly, louder as you close in.
  - **Drones are hauled by hand:** a diver finds a lost drone and pulls it back to a cradle, slowly. (An arm or a tow line on the sub, to handle things from the sub itself, is a possible later upgrade: #998.) Some missions bring replacement drones down from the surface instead.
  - **The sweep is valuable:** a drone flies an area out from the bay and reveals nearly everything the crew might want there, on the map table: terrain, infrastructure, hidden objective points and organic contacts. Each drone has a limited range and lifetime, so its picture is a snapshot that ages once it is done.
  - **Launched on command, always from the bay.** Once racked, charged and armed, drones are launched from the sub's **map table** while it is connected to the bay's subnetwork ("The network"; Tristan, 2026-11-28), one at a time, to refresh the picture over the dive. A full bay of three buys three sweeps, but every sweep starts from the bay's own location, so its coverage is centred there. A launch is loud: a thump and the drone's sonar pinging out across the area, which other things hear too. The sweep comes back to the network: the crew sees it while connected, so a drone launched from one junction is read at the next. Its dry chamber is the shared access cube (#1007, "The access cube" below), placed behind the hangar; the sub docks on its roof. The layout is `assets/models/facilities/drone_bay/program.yaml`; the locked concept art is in `assets/models/concepts/infrastructure/drone_bay/concept/`.

- **Automated lab** (Tristan, 2026-11-28): one compact armoured pod in the shape of a low **wedge** (a gable about 2.4 m long, Tristan, 2026-11-29, chosen from six module arrangements: grid, column, row, circle, wedge and top-loading deck), trawl-resistant like real seafloor observatory shrouds. Its sample carousel's hatch is on one gable end, its power cell housing on the other.
  - **Science modules, exactly as on the sub.** The pod's two sloped faces carry **six module bays**, three on each. They take the same science modules through the same standard interface as the sub's science bay (#529), which has three: each bay takes a module, and a module can be damaged and need swapping, a mission in itself. Modules include water state (temperature, salinity), chemistry (chlorine, arsenic), a **Geiger counter** (a signal of the big monster, in keeping with the eldritch, post-apocalyptic theme), acoustic and seismic. What it studies will tie into the narrative once that is settled.
  - **Samples are gathered by hand.** A sample carousel behind its own hatch fills sealed canisters; a diver swaps the cassette and the crew carries it home. Samples count only once they reach the surface (#1008).
  - **Data goes either way.** A **networked** lab sends its data over the network ("The network"); a break in its line means splicing the line and then **rebooting** the lab. A **satellite** lab is not on the network and runs on its own power; its data waits in the dry chamber, and it fails in its own ways: its power source runs down or out, a sensor module is damaged, a sample intake clogs or jams.
  - **The shared access cube** (#1007, "The access cube" below), the same one as the drone bay's, stands nearby, cabled to the pod for data and power, so every dry-space job at the drone bay works here too, and the sub docks on its roof.
  - **A gentle, constant sound:** pumps and intakes cycling softly. A sampling lab would not want to disturb its surroundings, so it is never conspicuous, only enough for the crew to notice. It attracts small fauna, which gather around and on it as real seafloor equipment becomes a reef.
  - **Rewards:** for now, the same as other objectives; with the two currencies (#1008) it pays data.
  - The layout is `assets/models/facilities/automated_lab/program.yaml` (the six arrangements tried are in its `variants/`); the locked concept art is in `assets/models/concepts/infrastructure/automated_lab/concept/`.

- **Within one dive** (#949). Dive maps are ephemeral: a dive's map and its sites are built for that dive and torn down after, with no fixed place in the regional map and no state carried between dives. A restored site is not wrecked again mid-dive (that would turn into whack-a-mole). How long help lasts depends on the site: the deterrent's is temporary (its cell drains); the sensor array's feed lasts the rest of the dive. Continuity between dives, if wanted later, would be a points tally of effort and success, not a persistent map.

#### The access cube

**A shared module** (Tristan, 2026-11-29, #1007) for reaching an unmanned site both from the sub and from the water. It's a small dry cube, about 4 × 3 × 3 m, for one or two crew, holding the site's console, its breakers, a data coil reader and a spares locker, so it's where the dry-space objectives happen: resetting computers, recovering data coils, replacing breakers.

- **From the water:** through the diver's lock on its side (flood, enter, drain).
- **From the sub:** the sub settles onto a docking saddle on the cube's roof. The dock connects it to the site's power and data, and the hatch at the saddle's centre mates the sub's floor lock-out. The crew climbs down into the cube and out through its side lock into the water, so docking never blocks the way outside.
- **Shared, not redrawn:** a site places the cube's own layout (`assets/models/facilities/access_cube/program.yaml`) with `include:`. The drone bay and the automated lab do.

#### The network

**Confirmed feature** (Tristan, 2026-11-28, #1001). Radio is famously poor underwater, so the crew never commands infrastructure remotely; Raindrop's seabed cables carry the data instead, and the sub reaches the network only by connecting to it at a junction.

- **Connecting.** Major hub and trunk junctions take a **hard dock**: the sub settles onto the roof of the junction's access cube ("The access cube"), its lock-out trunk mating the cube's roof hatch. Field junctions take a **cable connection**: a diver plugs a lead into a socket on the vault. Connected, the sub joins the **subnetwork** that junction is on: everything still linked to it through intact lines. Infrastructure cut off by a broken line sends nothing until the line is repaired.
- **Data.** While connected, the map table shows the subnetwork's picture live: contacts from sensor arrays, drone sweeps, lab data, and which sites are online. On disconnecting, the picture **freezes and dims**: contacts stay at their last known positions, change from solid blips to outlines and fade with time, but never vanish completely; the table shows how old the frozen picture is.
- **Control.** Networked infrastructure (drones, the deterrent pylon) is commanded from the **map table** while connected: its spatial view is what keeps networked controls organized.
- **Power.** Connected, the sub **charges its battery**, but only if its subnetwork has a live power source. The network can fragment into several subnetworks, each with its own source of a different strength (a full reactor on one, a station's backup generator on another), and charging speed follows the amperage available on the sub's subnetwork: always slower than the air depot, faster than the sub's own generator. It is not something the crew controls or manages, only a characteristic of the network that the system works out. Each junction carries a **readout** of available power and network health.
- **Exposure.** Connecting means sitting still beside a lit structure, as at the air depot, and a field junction's connection puts a diver outside. Checking in on the network is a small risk taken often.
- **Topology** (Tristan, 2026-11-29, #1057). Every site on the map is wired in. Field junctions serve the sites, trunk junctions gather an area, one major hub sits near the middle, and one or two heavy trunks run off the map's edge as external power sources, so the network reads as part of something larger.
- **Dead spots** (Tristan, 2026-11-29). Some lines are dead on every dive with no job attached, so parts of the map are dark. A crew may choose to fix a break it was not asked to, because it brings a site it wants back onto its subnetwork.
- **Splicing is the crew's choice** (Tristan, 2026-11-29, #1058; replaces the closed idea #992). A break sparks at its position on the line, found by eye and ear, and a diver holds to splice it. **Splicing a live line** is faster but risks a **shock** to the diver, through the dive suit model. **Switching the line off** at its live-side junction first makes the splice **safe**, at the cost of the trip and the slower hold. A line already dead at the break (its upstream breaker off, or nothing live upstream) is a safe splice either way. Shock odds and severity, and both splice times, are tunables (`NetworkRuntimeTuning`) set in playtest. When a line becomes whole with its breaker on, its markers relight amber **one at a time** from the live end toward the far end; dead lines show dim emergency red.
- **Breakers change only through the crew.** A junction's breakers share the sub's four states (on, off, tripped, blown). A diver switches or resets them by hand at the bay, and replaces a blown one with a breaker carried down from the sub (#996). Nothing trips one on its own during a dive.
- **No mid-dive breaks** (Tristan, 2026-11-29). Lines and breakers change only through the crew's actions; creatures and slumps do not cut lines during a dive.
- **Known beforehand** (Tristan, 2026-11-29; 2026-11-30, #1059). Cable routes, junctions and every site with its type are known from the expedition ship's survey, like the terrain. The map table always shows the whole network as a **base layer**: glowing infrastructure-neon lines, junction cubes and site glyphs, complete from the start of the dive, whether or not the sub is connected. As with the terrain, the survey is the dressing; the reason is to avoid an oppressive information desert. The base layer carries no live or dead state. While connected, a **live overlay** (#1662) splits it in two, connected or not, with no reason given (no power, a cut line and a destroyed junction look the same): the sub's subnetwork glows brighter, with packets visibly travelling along its lines and each junction flashing as one arrives, and everything else dims below the base layer. A lit junction beside a dark one that should be connected shows where a break is. On disconnecting, the overlay reverts to the base layer at once. Pinning a junction so a target survives disconnecting is a later idea (#1691).
- **Concepts:** layout #1057 (the constructor's layout stage, under *Generated dive sites*), model and connection #1058, map table layers and control #1059, assets #1060, breaker delivery #996.

## Audio direction

There is no music. Ambient sound is the backbone of the game, and its absence makes the ambience stand out.

- **Palette:** nature is soft and irregular (clicks, chirps, groans, growls, bubbles, currents, distant tectonic rumbles). The sub and infrastructure are mechanical and rhythmic (whirs, rumbles, clanks).
- **Sound carries information:** leaks hiss in 3D, hull creaks worsen with depth like an audio pressure gauge, and each creature is identifiable by ear.
- **The sonar operator hears what no one else does** and has to relay it out loud, which is itself a risk.
- **Silence is a set piece.** During silent running, the mix falls to breathing and the ocean. Keep real dynamic range for those moments.
- **Voices change with context:**

| Context | Treatment |
| --- | --- |
| Inside the sub | Sharp, metallic, short echo |
| Dive suit radio | Muffled and tinny |
| Radio from inside a facility | Faint and static-laced; degrades with walls and distance |
| Through the hull | Heavy, low, muffled thud |
| In person inside a facility | Larger, more open echo |

## Visual direction

Crisp, clean rendering that reads easily: neither low-poly nor high realism, conveying a lot of detail without heavy meshes (decision #1153). Triangle budgets are a performance tool, not a style: surface detail comes from materials (textures for pattern and relief, shaders for slope and curvature blending, triplanar projection on steep and organic surfaces, smooth normals where a surface is organic), and colours come from the palette. Architecture and machines stay hard-edged because they are built that way. No grain, static, dither or fuzzy filters. Lighting and atmosphere carry the mood.

- **Render style: dim, specular, smooth** (#2073, 2026-12-02). Surfaces are smooth and satin to glossy, so in low light they read by crisp highlights along edges and curves. Scenes stay dim with deep shadows, lit by one key or rim light and a few small glowing practical lights, with haze for depth. Exterior and cinematic views take a **mild** tilt-shift or miniature depth of field. Full write-up in [Render style](docs/render_style.md).
- **Volumetric fog** gives underwater light beams real shape and a short reach. It is built into Godot 4.
- **Marine snow** drifting through the lights reads instantly as deep ocean. It does not glow: a flake shows only where light reaches it (the sun near the surface, the headlights at depth), and it is densest at 200 m, where the sunlight is gone.
- **Organics carry their detail in surface materials** (M28). Creatures, plants and corals are smooth, simple meshes; their pattern and relief come from a texture family and a pattern mask on a live palette role, never from vertex colour or extra geometry. A unit test checks every organic surface has a role and every role a family (`docs/palette.md`, "Organic roles and families"; decision #371).
- **Strong silhouettes.** With little visible detail, creatures and structures are recognized by shape, so shape matters more than texture. Restrained surface treatment is welcome where it supports silhouette and never competes with it: the sub interior's worn industrial metal has low-contrast panel lines and light wear, and no grain or noise filter.
- **Light is gameplay.** The difference between white and red light should be obvious at a glance.
- **Infrastructure looks overbuilt:** rivets, heavy hatches, clear labels, backup systems, maintenance logs. Industrial, never sleek. The feel (industrial, utilitarian, competent) matters more than any specific detail.
- **Brutalist architecture:** Raindrop builds in smooth, angular concrete and steel. Its stations have massive stacked slabs, cantilevered tiers, splayed struts, repeated ribs, and deep-set ribbon windows. Hard angular structures stand against soft, sloping organic terrain.
- **Soft neon on the architecture:** amber, yellow and red light in lines, slots and windows, fading quickly into the dark. It sets the infrastructure apart from nature and shows how vast and isolating the ocean is. The sub's working lights stay white or red.
- **The sub is modern and utilitarian (M7).** A near-future research sub: satin, muted surfaces, backlit gauges, hidden cove lighting (lights behind fascias at the top of the walls, so light spills down the surfaces) with occasional point sources, holographic map displays, a glass dome over the pilot. Cabin lights dim so the crew can see out. The hull is generated from `assets/models/vehicles/sub_interior/program.yaml` by `tools/build_sub_hull.py`.
- **The water surface and surfacing light (M9).** The surface at depth 0 is a crisp low-poly wave plane, translucent and rippled: from below it transmits the sky (sun disc or bright patch), from above it reflects it; it is never drawn inside the hull. The sun is constant and the water absorbs it by depth (zones 0 to 3 below), so the approach to the surface is visible before the gauge shows it as colour and brightness returning: strong by day, faint at night. Day and night are Resource presets (sky, light colour, intensity, surface colours), dives always start in day and `--night` selects night, no cycle. The sky is drawn with a sun disc (`sky_day`) and fades behind the depth fog as the sub descends.
- **Terrain reads as real seabed.** Dive sites are continuous heightfields generated from a seed, never stacked boxes. Shelves, terraces and plains at several depths; fault cliffs; chasms with tributaries; collapse pits; seamounts; shallow banks (flat-topped platforms with a steep flank, 5–50 m below the surface, the only ground shallower than 60 m); channels cut by flow with sediment fans at their mouths; mudflats in basins; sand waves on soft ground; and crags, strata ledges and scree on rock. Erosion makes the large forms look carved by water and slumping rather than drawn: flow routing, incision, slump and transport-limited sediment routing run on the coarse grid, and the fine detail (rock against sediment, crags, strata, rugosity, scree, boulders) is added per tile. Station pads are levelled into the ground so a facility sits on a believable shelf. Ground is drawn on the world role material, so depth absorption and fog treat it like everything else, and the fog hides tiles before they pop in. The look reference is the renders of `tools/terrain_sketch/`. Terrain is tuned in the Terrain Lab editor plugin (`addons/terrain_lab/`; see its README), which runs the game's generator on the same input Resources and saves named configurations.
- Full detail and references are in [Art direction](docs/art_direction.md).

## Technical architecture

- **Engine:** Godot 4, the latest stable release when work starts. That was 4.7 at last check, with 4.8 in development ([GameDev.net](https://gamedev.net/news/4477/)).
- **Language: typed GDScript everywhere,** with type hints on every variable and function. GodotSteam has no official C# build; C# support goes through a community bindings project in open beta ([GodotSteam docs](https://godotsteam.pages.dev/getting_started/what_are_you_making)). Rewrite isolated hot spots later only if profiling demands it.
- **Platform:** PC on Steam. Being Steam-only is fine.
- **Python tools exception (#220):** game code and the Godot editor plugin are typed GDScript, but tooling under `tools/` may be Python, run with `uv`.
- **Asset pipeline:** `tools/asset_pipeline/` is a Python backend (`uv run asset <command>`) that takes an asset from concept art to a game-ready model: one command per stage, a manifest (`assets/models/<slug>/asset.yaml`) with provenance and lineage, and image, 3D and prompt-writer providers selected in `providers.yaml`. A Godot editor plugin (`addons/asset_studio/`) is its interface. Rejected variants and raw provider meshes stay in the git-ignored `.asset_work/`.
- **Export:** the Asset Studio plugin and the Python backend are development tools and are excluded from game exports.
- **Start-up runs behind a loading screen.** A dive opens on a full-screen screen that names the stage (terrain, erosion, network, placing sites, building the seabed near the start) and shows one bar. Terrain generation runs on a worker thread so the window never freezes, and the result is kept in a per-machine terrain cache keyed by seed, input digest and generator version, so a repeat start of the same seed skips the generator. Each peer generates its own terrain and shows its own screen; a peer is placed into the dive only when the ground around its start is built, and the host never waits for clients. Headless runs (tests, the autotest) generate synchronously.

### Networking

- **Listen server.** One player hosts through a Steam lobby, and friends join through Steam. GodotSteam's multiplayer peer plugs into Godot's built-in multiplayer (spawners, synchronizers, RPCs).
- **The host is authoritative.** It simulates the sub's physics, creatures, noise and objectives. Clients send intents, such as setting valve 3 to 0.4.
- **Build on local networking first.** Develop with Godot's ENet peer and several local instances, then swap to Steam. Keep peer creation behind one function.
- A slow, heavy sub tolerates latency well.

### Generated dive sites

Terrain is one stage of the **dive map constructor** (#981), which coordinates composition, terrain, placement, decoration and site instantiation from one dive seed split into a sub-seed per stage. The terrain stages are the concept #980.

- **Station-list interface.** The terrain takes a station list Resource and a seed. Each entry is type-agnostic: id, depth band, footprint radius, maximum pad relief and optional feature attractors (a named feature with a hard distance limit and/or a soft weight). The terrain never knows what a station is. It returns the height, sediment and rock grids, feature fields, start point, apex territory (one body of deep water flooded with a minimum passage width, sized as a share of the map's water volume and gated on a minimum of that share) and each station's placement and pad level. A placeholder list stands in until composition exists.
- **Stages at load:** macro landforms, an early gate, macro erosion, feature fields, start and territory, placement, a late gate and the network layout (below). A failed gate means the next terrain seed; the retry policy belongs to the constructor.
- **Layout stage: the network** (`NetworkStage`, `src/terrain/network/`; #1057). After the late gate, from the placed sites, the macro (10 m) heights, the chasm and cliff fields and its own sub-seed (derived from the terrain seed, so tuning it never disturbs terrain or placement). Three steps, each a static, deterministic class:
  1. **Topology** (`JunctionLayout`): every placed site joins one field junction (two lines out to sites, one up to its trunk junction); field junctions are gathered into trunk junctions (four or more lines each where there are fields enough); the trunks hang off one hub near the map centre (4 to 7 heavy lines, one per gland; a second trunk input for redundancy is a later idea, #1818); one or two trunk junctions nearest the edge send a line off the map to an external power source. Junctions are sites in their own right: each is placed near what it serves on ground within its footprint and relief limits (the three junction layouts), and if none is clean the least-bad cell is used, so connection is never refused.
  2. **Routing** (`LineRouter`): each line is a least-cost path over the macro grid, costing slope and entering chasm or cliff cells (so cables drape along gentle ground and cross chasms where narrowest, but never refuse to connect), pulled taut, rounded and draped on the terrain, with route markers every 50 m. **Cables leave through their glands** (#1782): the route is searched between the two glands' exit points, one `gland_exit_m` plus one `min_bend_radius_m` out along each gland's axis, not between junction centres. At each end a `GlandLead` joins the gland to the route: the cable runs straight out along the gland axis for `gland_exit_m`, then curls onto the route heading with no bend tighter than `min_bend_radius_m`, and, being heavy, sags from the gland's exit height to the seabed, steepest at the gland, reaching the ground within `drape_distance_m` and never rising above the exit height. A line's polyline is its start lead, the route, then the end lead reversed (an off-map line has no end gland). Leads and routes may cross or lie over one another; there is no avoidance. Defaults are `gland_exit_m` 2 m, `min_bend_radius_m` 3 m and `drape_distance_m` 12 m, all in `NetworkTuning`, to be set by eye in the look review (#1781).
  3. **State** (`NetworkState`, `WorkBinder`): sources (external trunks, plus any site whose type carries a plant, with a strength rolled per plant kind), a seeded fraction of lines dead with no job attached (a break at a position along the line, or a tripped or blown breaker), and the composition's bought junction work (#1028) bound to a real line or breaker, preferring one that cuts off a site the dive's other work needs. Nothing changes during the dive except through the crew's actions.

  The result is a `NetworkRecord` on the terrain output (junctions with a breaker per outgoing line, lines with polyline, markers and live or dead state, sources, work bindings), consumed by the runtime network model, the scene builder, the map table and later the Terrain Lab. Every parameter (junction counts and spacing, routing costs, source strengths, the dead-line fraction, marker spacing) is the `NetworkTuning` Resource. Like terrain it is unsynced: every peer builds the same record. The generator does not yet pass plants or composed work into the stage, so for now sources are the external trunks and no work is bound.
- **Terrain dressing** (concept #1156, milestone M25). Dressing is two maps on the generator's 10 m grid, then a registry of things to put on them; all deterministic from the terrain seed and unsynced.
  - **Landform classes** (`LandformClasses`): a geomorphon-style class per cell from the macro heights at a stated scale: flat, peak, ridge, shoulder, spur, slope, hollow, footslope, valley, pit. Stored as `TerrainOutput.landform_classes`.
  - **Biomes** (`BiomeMap`, `BiomeDef` Resources under `assets/biomes/`): blended weights per cell. A biome names its depth range, allowed landforms, slope, sediment and vent-distance limits, and a priority; weights ramp in at the limits with seeded jitter so borders interleave. Five exist: mud flat, reef, sediment plain, vent field and hard ground.
  - **Decoration registry** (`DecorationRegistry`, `DecorationDef` Resources under `assets/decorations/`): abiotic props, depth-filtered biotic props and spawners (which own their mobile creatures). Each entry lists its biomes, optional landform and slope limits, density, clustering, scale and rotation, and whether it collides. Adding a file adds an entry; no code names an asset. The `Decorator` places entries per tile near the sub and `DecoratorTile` draws one batch per prop mesh.
  - **Inspection.** The Terrain Lab has a landform overlay and a biome overlay (palette colours, with a legend in the map view) and a decorations toggle, remembered per machine like the other layers. The toggle is passed to the preview scene, which adds the decorated area around the start; **B** in the preview adds or frees it.
- **Tiles.** The ground is cut into fixed tiles drawn with distance culling, each ending just past the fog distance; collision exists only on tiles near the sub and the apex. The holographic maps use the coarse 10 m grid.
- **Background fill.** After the macro stage the dive starts once the start area is ready. Detail (2 m cells, per tile with a margin) fills in on the `WorkerThreadPool`, nearest the start first, and queries on unfinished tiles read the coarse grid.
- **Deterministic and unsynced.** Everything derives from the terrain sub-seed, the station list and the rules (Resources, tunable by the tuning plugin, #1004), so every peer builds the same map and nothing terrain-related is synced.

### Walking inside a moving sub

Decide this on day one: the crew moves in the sub's own frame of reference, so the sub's motion never slides players around. Tilt changes the apparent direction of gravity, which also makes trim easy to build.

**Decided:** the interior is a still scene. The sub's hull model moves through the outside world, and the view outside is composed from the sub's transform. Player positions sync in sub-local space, never world space.

### Depth zones and the light model

Decided in #874 and #881 (concept #875). The water column is divided into bands of 50 m (`WaterLight.ZONE_HEIGHT_M`, one named constant that lighting uses now and missions use later):

| Zone | Depth | What it is |
| --- | --- | --- |
| 0 | 0 to 50 m | The surface layer. Bright; sky and sun visible from below. |
| 1 | 50 to 100 m | Still easy to see what is going on. |
| 2 | 100 to 150 m | Noticeably darker. |
| 3 | 150 to 200 m | Very dark: light is barely there at the top, gone by the bottom. The surface cannot be seen. Dark blue water. |
| 4 | 200 to 250 m | Absolutely black. |

The zone count and height are what play will tune; the light profile is stated against zones, so it follows.

**Revision (#1722, #1731): depth bands for life and missions.** The 50 m zones above stay as the description of the light curve, but for life and later missions they are replaced by four bands that widen with depth. Each boundary is about 3.3 times the previous one (30, 100, 330), rounded, and the last band is capped at the deepest ground:

| Band | Depth |
| --- | --- |
| Sunlit | 0 to 30 m |
| Twilight | 30 to 100 m |
| Dim | 100 to 300 m |
| Dark | 300 m to the floor (about 500 m) |

One `DepthBands` Resource (`assets/biota/depth_bands.tres`, `src/terrain/decoration/depth_bands.gd`) holds the names and boundaries; the deepest ground is read from the terrain, never a literal. **Lighting stays in metres:** `WaterLight` and its light curve are unchanged by the bands.

- **The sun is constant.** Its energy and colour never change with the sub's depth. Darkness comes from absorption.
- **Absorption is per channel** (`WaterLight`, mirrored by `water_light.gdshaderinc`): red is gone within zone 0, green fades through zones 1 and 2, blue lingers into zone 3 and is cut to exactly zero at 200 m (`LIGHT_GONE_DEPTH_M`).
- **Two terms, built in different places** (#881). The sun path, by the depth of the lit surface, is applied in the world materials (`WorldRoleMaterial`, directional light only; spot and omni lights, which are the crew's own, are untouched). The view path, the water between the eye and the surface, is a post pass (`water_path.gdshader`): per-channel Beer-Lambert attenuation over the length of water on the line of sight, clipped at the drawn waterline and at the hull, plus the water's own scattered colour. It replaces the environment's distance fog under water, and above the drawn waterline the medium is air.
- **Transparents attenuate themselves.** The post pass is applied to opaque geometry; things drawn after it (marine snow, the ocean surface's underside, the dome glass) apply the same view-path attenuation in their own shaders through `water_light.gdshaderinc`, so they agree with the world behind them. The surface sits at depth 0, where the sun-path factor is 1.
- **No ambient light at depth.** Skylight is absorbed on the same curve, so below zone 3 there is no light except what the crew brings. Lights have to matter.
- **Marine snow is unlit** by any glow: it is lit by the sun and the headlights like everything else.
- **World roles absorb, interior roles don't.** The cabin is lit by cabin lights in the still frame and never absorbs ([palette](docs/palette.md)).

### Rendered versus physics surface

Physics puts the surface at world y = 0: `is_surfaced()`, depth gauges, audio, the lighting ramp, the flood vent and leaks all read physics depth. The *drawn* sea sits lower, so that the surfaced sub looks to float with the water a third of the way up the pilot's dome and the pilot sees sky in the upper two thirds. `OceanSurface.render_offset_m()` derives the offset from the empty, fully blown sub's waterline (`SubPhysicsModel` mass and displacement through the hull section from `SubLayout`) and the dome's centre and diameter; `OceanSurface.SURFACE_Y` is the negative of it, computed once at startup, and only the ocean mesh, marine snow and the dev overlay read it. **Known choice (#165):** seen from outside, the hull would ride high, because the water is drawn below where physics floats it.

### Interactables

One reusable component for every physical control: a value, a range, a noise profile tied to how fast it changes, and network sync. The player moving it sees the response immediately, and the host confirms it.

### Noise system

- Runs on the host. Sources register their loudness, which sums into the sub's noise level. Ambient zones add background, and creatures query the result.
- Voice loudness is measured on the host from the voice data it receives, so no client can fake being quiet. **Decided (#8):** the prototype has no in-game voice, so each player's machine measures its own mic and sends the loudness to the host. Once Steam Voice is in, the same function moves to the host. The first playtest runs uncalibrated; a "speak normally" calibration step is a deferred option (#17) if mic differences prove unfair.

### Voice

- Steam Voice through GodotSteam: capture with getVoice, send, then decompressVoice, which returns raw 16-bit mono audio at any rate from 11,025 to 48,000 Hz ([Steamworks docs](https://partner.steamgames.com/doc/api/ISteamUser)).
- Feed each player's voice into a 3D audio source, then route it through audio buses with filters and reverb set by context.

### Content and saves

- Creatures, equipment, objectives and dive sites are Godot Resources, so they can be tuned without code changes.
- The host owns the expedition save and writes it between dives.

### Conventions for Claude Code

- Small, single-purpose scenes; signals over hard references between systems.
- Autoloads only for true globals: networking, noise and audio routing.
- No HUD elements unless the design calls for an in-world screen.

## First prototype

The prototype answers one question: is it tense and fun to coordinate a sub when talking is dangerous? It should be light enough to build quickly while still exercising every core system.

### In scope

- [x] Two to four players over local ENet networking
- [x] Walking inside the sub in its own frame of reference
- [x] Pilot steering and diving planes on WASD
- [x] Engine order telegraph at the engineering station (replaced in M7 by a throttle at the helm)
- [x] Ballast valves that flood and blow the tanks
- [x] One recurring leak with a field patch
- [x] The noise system and two-needle gauge, with each player's mic loudness feeding the noise level
- [x] One blind, sound-hunting apex monster with the full escalation ladder
- [x] Minimal passive sonar: a hydrophone the operator turns, with directional audio only they hear. No active ping and no 3D display. (Later, the bearing display on the station bezel adds a chart overlay of marks; there is still no sonar picture.) This is the hardest system to calibrate, so expect to rework it many times.
- [x] One small vertical map with two or three shelves
- [x] One objective: a scan taken from the sub
- [x] A played descent and ascent; the dive ends on surfacing

### Out of scope

Steam integration and in-game voice, expeditions, cargo, divers, facilities, upgrades, other creatures, the hub, the field guide, and an art pass. Until in-game voice exists, playtest crews talk over an external voice app while the game measures each player's mic locally.

### What success looks like

- Crews start whispering, calling out tersely and going silent without being told to.
- Players can read where the monster is on the escalation ladder from sound alone.
- After a loss, the crew can say what gave them away.

## Open questions and things to watch

### Still open

- Expedition routing: free routing (the lean) or a node map
- Whether to add a fourth loop above expeditions, and how long it would run
- How sonar is actually operated; this is the highest-risk system
- Whether recoveries get a hard cap, or the sub's condition alone ends an expedition
- Whether the thermocline and rhythmic-detection mechanics make the cut
- The field patch mini-game
- **Fuel** (#533): whether the generator burns fuel in dives, as a fourth resource beside air, O2 and scrubbers. Not modelled for now; the hub's soft limits already name fuel for range.
- Electrics: what an overload trip looks like in play; where lines run and where they can break (one idea: visible cable trays that break only at a few junction boxes); which systems get breakers
- What the drop-weight release costs
- ~~Whether charts stays its own station~~ Decided in M7: the map table is a shared holographic chart anyone can use; the pilot has a heading-up copy.
- Whether to lock out crews of two. The lean is no lock, but no design effort goes toward two-person crews: target four, keep three viable.
- ~~Distinct sub types~~ (three classes, see *Sub classes*); hardware variants and sub families
- Life support: ~~what happens at incapacitating CO2~~ (incapacitation and rescue; the sub is lost when everyone
  is down), ~~whether CO2 vents when the sub surfaces or docks~~ (it vents at the surface in about 30 s),
  ~~whether O2 depletion and low-O2 effects are modelled~~ (empty tank leads to the impairment ladder, faster),
  ~~the alarm chime and the CO2/O2 lamp labels~~ (decided above); still open: whether the storage holes angle
  toward the player; whether the pivoting canister carriage is worth adding later; where the double-needle rate
  gauge sits on the panel. Decided in chat: two active ports with open
  cradles and six storage holes, a canister lasts four crew about 15 minutes, the station is a wall unit on
  the port-side hull of engineering carrying the O2 gauge.

### Watch in playtesting

- Whether the tow winch on the minor module rack leaves its operator only staring at a tension gauge; if so it moves back to the pilot (#2365)
- Whether pipeline inspection holds interest: with obvious faults, the traverse has to carry it
- Whether the seabed survey is fun or a chore: slow, precise piloting along lanes for a long time (#2420)
- Crews losing the sub on purpose to reset damage, which the recovery model is meant to prevent
- Upgrades making later play too easy
- Sonar becoming a chore
- Too many creatures cluttering the tension
- Whether every loss feels earned rather than random
- Whether dives actually land near 30 minutes. A scripted autopilot with no monster finishes the prototype dive in about 7.5 minutes (it was about 8 before M7 doubled the sub's responsiveness). A real crew hiding from the apex will take longer, but the prototype site is likely well short of 30.

## Sources

- [NOAA Ocean Explorer: the Medusa red-light camera](https://oceanexplorer.noaa.gov/?p=5896)
- [WHOI: the stoplight loosejaw](https://www.whoi.edu/?p=606840)
- [GameDev.net: Godot 4.7.1 release](https://gamedev.net/news/4477/)
- [GodotSteam: choosing a version](https://godotsteam.pages.dev/getting_started/what_are_you_making)
- [Steamworks: ISteamUser and Steam Voice](https://partner.steamgames.com/doc/api/ISteamUser)
- [Arieli et al., Personal CO2 scrubbing device for use in a disabled submarine (2009)](https://consensus.app/papers/details/w:70a9db96-fdb7-47bc-a3fd-a4b0c995e634/): soda lime canister performance against one person's CO2 output in a sealed chamber
- [Pollock et al., Storage of partly used rebreather CO2 absorbent canisters (2018)](https://consensus.app/papers/details/w:5095000a-659a-4718-ab87-8f72e6ddea60/): canister life defined by breakthrough
- [Silvanius et al., Temperature stick CO2 absorbent monitors in diving rebreathers (2019)](https://consensus.app/papers/details/w:a6843d5a-5f2a-4d7f-8270-34defb372c74/): monitoring the reaction front
- [Rendell et al., Effect of environmental conditions on CO2 absorption using soda lime (2003)](https://consensus.app/papers/details/w:bc914ece-28f4-40b6-a888-d34f87dca18f/): cold and pressure reduce rate and capacity
- [NIOSH: carbon dioxide IDLH documentation](https://cdc.gov/niosh/idlh/124389.html): 40,000 ppm IDLH, occupational limits
- [National Research Council: Emergency and continuous exposure guidance levels for selected submarine contaminants, chapter 3 (2007)](https://www.nationalacademies.org/read/11170/chapter/6): submarine CO2 limits and effects
- [Engineering ToolBox: CO2 emission from the human body vs activity](https://www.engineeringtoolbox.com/co2-persons-d_691.html)
