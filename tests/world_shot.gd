class_name WorldShot
extends Node
## Renders a review shot of the game scene from a named viewpoint at a chosen depth (needs a display server; see
## tools/shot.sh, which wraps this). Single player, no networking, no input; it quits on its own.
##   godot --path . res://tests/world_shot.tscn -- <camera> [--depth <m>] [--light day|night] [--out <png>]
##       [--size WxH] [--frames <n>] [--sheet <d1,d2,...>] [--no-creatures] [--lamps on|off] [--seed <n>]
##       [--floor [<m>]]
## Cameras: the program's cameras by id (assets/models/vehicles/sub_interior/program.yaml, via layout.json),
## `pilot_eye` (seated at the helm, level) and `outside_<dir>` (dir: bow, stern, port, starboard, top, bottom).
## `bank_top` and `bank_edge` are world cameras on the terrain's shallows (the names date from the flat-topped banks,
## #2311): 3 m over the highest ground looking down its slope, and 3 m over the
## ground where it falls below BANK_EDGE_DEPTH_M looking back up. They ignore --depth (the sub sits 30 m behind).
## `--seed` picks the terrain.
## `--floor [<m>]` sits the sub <m> metres (default 4) over the seabed, at the terrain sample nearest the start whose
## ground is at each --depth (so a sheet of depths shows each band's floor); without it the sub floats in open water.
## Depth is metres below the physical surface (0). `--sheet` tiles one shot per depth, with captions, into --out.
## `biome_<id>` (#2379) stands in the heart of that biome's ground (`assets/biomes/<id>.tres`: mud_flat, reef,
## sediment_plain, vent_field, hard_ground) on the 2 m detail ground, to judge the terrain material where the game draws
## it. `--views diver,sub,far` (default all three) tiles one shot per view: a diver's eye (1.7 m over the floor, looking
## 8 m ahead), the sub's (10 m, 30 m ahead) and a long view (20 m, 120 m ahead, past the material's detail distance).
## The sub waits 25 m behind and 4 m above the eye, its headlight aimed at the view's target; they ignore --depth.

const GAME_SCENE: PackedScene = preload("res://src/game/game.tscn")
const LAYOUT_PATH: String = "res://assets/models/vehicles/sub_interior/layout.json"
const DEFAULT_FRAMES: int = 20
const OUTSIDE_DISTANCE_M: float = 9.0
const CAPTION_HEIGHT: int = 56
const QUIT_GRACE_S: float = 5.0
const BANK_CAMERAS: Array[String] = ["bank_top", "bank_edge"]
const BANK_EYE_M: float = 3.0
const BANK_EDGE_DEPTH_M: float = 50.0
const BANK_LOOK_M: float = 40.0
const BANK_SUB_BEHIND_M: float = 30.0
const FLOOR_DEFAULT_HEIGHT_M: float = 4.0
const BIOME_PREFIX: String = "biome_"
## A world camera out in front of a rock formation (M36.5), looking at its face.
const FORMATION_CAMERA: String = "formation"
## The formation picked: the nearest the start of those at least this tall.
const FORMATION_MIN_DROP_M: float = 15.0
## How far out past the face's foot the camera stands, and how high over the ground.
const FORMATION_OUT_M: float = 45.0
const FORMATION_EYE_M: float = 8.0
## A world camera on a chasm's rim (M36.7), looking out over the rim cap's slabs to the lip of the wall: the chasm wall
## with a cap nearest the start. It stands this far back from the top of the face and up over the ground, and looks at
## the ground this far behind the lip (the lamps light little more than about 40 m).
const CHASM_CAMERA: String = "chasm"
const CHASM_BACK_M: float = 25.0
const CHASM_UP_M: float = 16.0
## Walls shallower than this are passed over; the ground under the camera must lie within this of the slab's top; slabs
## smaller than this are passed over.
const CHASM_MIN_DROP_M: float = 40.0
const CHASM_LEVEL_M: float = 6.0
const CHASM_MIN_SLAB_M2: float = 60.0
## Longest wait for the formation to stream in before the shot is taken anyway.
const FORMATION_WAIT_S: float = 90.0
## Per view: [eye height over the floor (m), how far ahead the view's target lies on the floor (m)].
const BIOME_VIEWS: Dictionary = {"diver": [1.7, 8.0], "sub": [10.0, 30.0], "far": [20.0, 120.0]}
const BIOME_SUB_BEHIND_M: float = 25.0
const BIOME_SUB_ABOVE_M: float = 4.0
## Cells this close to the map's edge are never picked, so a view does not look off the map.
const BIOME_EDGE_CELLS: int = 16

var _game: Game
var _cam: Camera3D
var _depth: float = 0.0
var _bank_sub: Vector3 = Vector3.ZERO
var _bank_look: Vector3 = Vector3.ZERO
var _banked: bool = false
var _floor_height: float = -1.0
var _floor_out: TerrainOutput
var _sub_angles: Vector3 = Vector3.ZERO


## Parsed command line. `errors` is empty when the arguments are usable.
static func parse_args(args: PackedStringArray) -> Dictionary:
	var out: Dictionary = {
		"camera": "", "depth": 0.0, "depths": [] as Array[float], "light": "day", "lamps": "", "out": "",
		"size": Vector2i(1280, 720), "frames": DEFAULT_FRAMES, "sheet": false, "no_creatures": false, "seed": -1, "floor": -1.0, "views": [] as Array[String], "errors": [] as Array[String],
	}
	var errors: Array[String] = out["errors"]
	var i: int = 0
	while i < args.size():
		var a: String = args[i]
		var val: String = ""
		var took_next: bool = false
		if a.begins_with("--") and a.contains("="):
			val = a.get_slice("=", 1)
			a = a.get_slice("=", 0)
		elif a.begins_with("--") and i + 1 < args.size():
			val = args[i + 1]
			i += 1
			took_next = true
		match a:
			"--depth":
				if not val.is_valid_float():
					errors.append("--depth needs a number of metres, got '%s'" % val)
				else:
					out["depth"] = float(val)
			"--light":
				if val != "day" and val != "night":
					errors.append("--light must be day or night, got '%s'" % val)
				else:
					out["light"] = val
			"--lamps":
				if val != "on" and val != "off":
					errors.append("--lamps must be on or off, got '%s'" % val)
				else:
					out["lamps"] = val
			"--out":
				out["out"] = val
			"--size":
				var p: PackedStringArray = val.to_lower().split("x")
				if p.size() != 2 or not p[0].is_valid_int() or not p[1].is_valid_int() or int(p[0]) < 16 or int(p[1]) < 16:
					errors.append("--size must be WxH, got '%s'" % val)
				else:
					out["size"] = Vector2i(int(p[0]), int(p[1]))
			"--frames":
				if not val.is_valid_int() or int(val) < 1:
					errors.append("--frames needs a positive integer, got '%s'" % val)
				else:
					out["frames"] = int(val)
			"--no-creatures":
				# A flag: it takes no value, so give back the word the generic reader consumed.
				if took_next:
					i -= 1
				out["no_creatures"] = true
			"--floor":
				# The height is optional: a following option or camera name is not its value.
				if took_next and not val.is_valid_float():
					i -= 1
					out["floor"] = FLOOR_DEFAULT_HEIGHT_M
				elif took_next or val.is_valid_float():
					if float(val) <= 0.0:
						errors.append("--floor needs a positive height in metres, got '%s'" % val)
					else:
						out["floor"] = float(val)
				else:
					out["floor"] = FLOOR_DEFAULT_HEIGHT_M
			"--views":
				var views: Array[String] = []
				for v: String in val.split(",", false):
					if BIOME_VIEWS.has(v):
						views.append(v)
					else:
						errors.append("--views takes %s, got '%s'" % [", ".join(PackedStringArray(BIOME_VIEWS.keys())), v])
				out["views"] = views
			"--seed":
				if not val.is_valid_int():
					errors.append("--seed needs an integer, got '%s'" % val)
				else:
					out["seed"] = int(val)
			"--sheet":
				var depths: Array[float] = []
				for d: String in val.split(",", false):
					if d.is_valid_float():
						depths.append(float(d))
					else:
						errors.append("--sheet needs depths like 0,20,100, got '%s'" % val)
						depths = []
						break
				if depths.is_empty() and errors.is_empty():
					errors.append("--sheet needs at least one depth")
				out["sheet"] = true
				out["depths"] = depths
			_:
				if a.begins_with("--"):
					errors.append("unknown option %s" % a)
				elif String(out["camera"]) == "":
					out["camera"] = a
				else:
					errors.append("unexpected argument '%s'" % a)
		i += 1
	if String(out["camera"]) == "":
		errors.append("a camera name is required")
	elif camera_spec(String(out["camera"])).is_empty():
		errors.append("unknown camera '%s'" % out["camera"])
	if bool(out["sheet"]):
		pass
	else:
		out["depths"] = [float(out["depth"])] as Array[float]
	if String(out["camera"]).begins_with(BIOME_PREFIX) and (out["views"] as Array).is_empty():
		out["views"] = Array(BIOME_VIEWS.keys(), TYPE_STRING, "", null)
	return out


## Viewpoint for a camera name, in the interior frame: {pos: Vector3, look: Vector3, fov: float (vertical, degrees)}.
## Empty when the name is not known.
static func camera_spec(id: String) -> Dictionary:
	if id in BANK_CAMERAS:
		return {"bank": id.trim_prefix("bank_"), "fov": 60.0}
	if id == FORMATION_CAMERA:
		return {"formation": true, "fov": 60.0}
	if id == CHASM_CAMERA:
		return {"formation": true, "chasm": true, "fov": 60.0}
	if id.begins_with(BIOME_PREFIX):
		var biome: String = id.trim_prefix(BIOME_PREFIX)
		for d: BiomeDef in BiomeMap.load_defs():
			if String(d.id) == biome:
				return {"biome": biome, "fov": 70.0}
		return {}
	if id.begins_with("outside_"):
		return _outside_spec(id.trim_prefix("outside_"))
	var cams: Array = _layout_cameras()
	if id == "pilot_eye":
		var seat: Dictionary = _find_camera(cams, "pilot_view")
		if seat.is_empty():
			return {}
		var p: Vector3 = _to_interior(seat["pos"] as Array)
		return {"pos": p, "look": p + Vector3(0, 0, -1), "fov": 75.0}
	var c: Dictionary = _find_camera(cams, id)
	if c.is_empty() or not c.has("pos") or not c.has("look"):
		return {}
	var pos: Vector3 = _to_interior(c["pos"] as Array)
	var spec: Dictionary = {"pos": pos, "look": _to_interior(c["look"] as Array), "fov": 60.0}
	if c.has("lens_mm"):
		spec["fov"] = rad_to_deg(2.0 * atan(12.0 / float(c["lens_mm"])))
	return spec


## The program's camera ids, then `pilot_eye` and the exterior names.
static func camera_names() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for c: Dictionary in _layout_cameras():
		out.append(String(c["id"]))
	out.append("pilot_eye")
	out.append_array(PackedStringArray(BANK_CAMERAS))
	out.append(FORMATION_CAMERA)
	for d: BiomeDef in BiomeMap.load_defs():
		out.append(BIOME_PREFIX + String(d.id))
	for d: String in ["bow", "stern", "port", "starboard", "top", "bottom", "up"]:
		out.append("outside_" + d)
	return out


## Where to sit the sub for `--floor`: the sample point whose ground is closest to [param depth] metres down (ties go to
## the one nearest [param near]), with the sub [param height] metres over it. {pos: Vector3, ground: float}.
static func floor_view(out: TerrainOutput, depth: float, height: float, near: Vector3 = Vector3.ZERO) -> Dictionary:
	var h: TerrainGrid = out.height
	var best: Vector2i = Vector2i.ZERO
	var best_score: float = INF
	for j: int in range(h.nz):
		for i: int in range(h.nx):
			var w: Vector2 = h.cell_to_world(i, j)
			var score: float = absf(h.get_cell(i, j) + depth) + 0.0001 * Vector2(w.x - near.x, w.y - near.z).length()
			if score < best_score:
				best_score = score
				best = Vector2i(i, j)
	var at: Vector2 = h.cell_to_world(best.x, best.y)
	var ground: float = h.sample(at.x, at.y)
	return {"pos": Vector3(at.x, ground + height, at.y), "ground": ground}


## World-space view of the shallowest bank in [param out]: {pos, look, found}. `top` stands over the highest ground and
## looks down the steepest descent; `edge` stands where that descent first drops below BANK_EDGE_DEPTH_M and looks
## back up it. `found` is false when the map has no ground shallower than the edge depth.
static func bank_view(out: TerrainOutput, which: String) -> Dictionary:
	var h: TerrainGrid = out.height
	var top: Vector2i = Vector2i.ZERO
	var best: float = -INF
	for j: int in range(h.nz):
		for i: int in range(h.nx):
			if h.get_cell(i, j) > best:
				best = h.get_cell(i, j)
				top = Vector2i(i, j)
	var path: Array[Vector2i] = [top]
	var cur: Vector2i = top
	while h.get_cell(cur.x, cur.y) > -BANK_EDGE_DEPTH_M:
		var next: Vector2i = cur
		var low: float = h.get_cell(cur.x, cur.y)
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
			var n: Vector2i = cur + d
			if h.in_bounds(n.x, n.y) and h.get_cell(n.x, n.y) < low:
				low = h.get_cell(n.x, n.y)
				next = n
		if next == cur or path.has(next):
			break
		cur = next
		path.append(cur)
	var tw: Vector2 = h.cell_to_world(top.x, top.y)
	var ew: Vector2 = h.cell_to_world(cur.x, cur.y)
	var found: bool = best > -BANK_EDGE_DEPTH_M and cur != top
	var down: Vector2 = (ew - tw).normalized() if found else Vector2(0.0, 1.0)
	var at: Vector2 = tw if which == "top" else ew
	var dir: Vector2 = down if which == "top" else -down
	var ground: float = h.sample(at.x, at.y)
	var pos: Vector3 = Vector3(at.x, ground + BANK_EYE_M, at.y)
	var ahead: Vector2 = at + dir * BANK_LOOK_M
	var look: Vector3 = Vector3(ahead.x, h.sample(ahead.x, ahead.y) + BANK_EYE_M, ahead.y)
	return {"pos": pos, "look": look, "found": found}


## World-space view of a rock formation in [param out]: {pos, look, found}. The formation is the one nearest the start
## of those at least [constant FORMATION_MIN_DROP_M] tall; the camera stands [constant FORMATION_OUT_M] out past the
## foot of its middle, [constant FORMATION_EYE_M] over the ground, and looks at the middle of the face.
static func formation_view(out: TerrainOutput) -> Dictionary:
	var best: RockFormations.Formation = null
	var best_d: float = INF
	for fm: RockFormations.Formation in out.formations:
		if fm.line.size() < 2 or fm.median_drop() < FORMATION_MIN_DROP_M:
			continue
		var m: Vector2 = fm.line[fm.line.size() / 2]
		var d: float = m.distance_to(Vector2(out.start.x, out.start.z))
		if d < best_d:
			best_d = d
			best = fm
	if best == null:
		return {"pos": Vector3.ZERO, "look": Vector3.FORWARD, "found": false}
	var i: int = best.line.size() / 2
	var fv: float = best.foot_v[i] if i < best.foot_v.size() else 0.0
	var at: Vector2 = best.line[i] + best.normal[i] * (fv + FORMATION_OUT_M)
	var pos: Vector3 = Vector3(at.x, out.height.sample(at.x, at.y) + FORMATION_EYE_M, at.y)
	var face: Vector2 = best.line[i] + best.normal[i] * (fv * 0.4)
	var look: Vector3 = Vector3(face.x, (best.top[i] + best.foot[i]) * 0.5, face.y)
	return {"pos": pos, "look": look, "found": true}


## World-space view of a chasm wall's rim cap in [param out]: {pos, look, found}. Of the capped chasm walls at least
## [constant CHASM_MIN_DROP_M] deep, the slab that shows (at least [constant CHASM_MIN_SLAB_M2] across) nearest the start
## with level ground behind it (within [constant CHASM_LEVEL_M] of the slab's top where the camera stands); the camera
## stands [constant CHASM_BACK_M] behind the slab, [constant CHASM_UP_M] over the ground, and looks at it and out over
## the lip, so the sub's lamps behind it reach the cap.
static func chasm_view(out: TerrainOutput) -> Dictionary:
	var best: Dictionary = {"pos": Vector3.ZERO, "look": Vector3.FORWARD, "found": false}
	var best_d: float = INF
	var start: Vector2 = Vector2(out.start.x, out.start.z)
	for fm: RockFormations.Formation in out.formations:
		if fm.kind != &"chasm" or fm.cut == null or fm.cut.cap == null or fm.line.size() < 2:
			continue
		if fm.median_drop() < CHASM_MIN_DROP_M:
			continue
		var p: RockCut.Profile = fm.cut
		for sl: RockRim.Slab in p.cap.slabs:
			if not sl.shows or absf(_area(sl.uw)) < CHASM_MIN_SLAB_M2:
				continue
			var c: Vector2 = Vector2.ZERO
			for q: Vector2 in sl.uw:
				c += q / float(sl.uw.size())
			var mid: Vector2 = p.cap.xz(p, c.x, c.y)
			var d: float = mid.distance_to(start)
			if d >= best_d:
				continue
			var at: Vector2 = p.cap.xz(p, c.x, c.y + CHASM_BACK_M)
			var g_at: float = out.height.sample(at.x, at.y)
			if absf(g_at - sl.top) > CHASM_LEVEL_M:
				continue
			best_d = d
			best = {"pos": Vector3(at.x, g_at + CHASM_UP_M, at.y), "look": Vector3(mid.x, sl.top, mid.y), "found": true}
	return best


static func _area(poly: PackedVector2Array) -> float:
	var a: float = 0.0
	for k: int in poly.size():
		a += poly[k].cross(poly[(k + 1) % poly.size()])
	return a * 0.5


## World-space view in the heart of [param biome]'s ground: {pos, look, found, weight}. The cell is the one where the
## biome's weight, averaged over its 3 by 3 neighbours, is highest (gentler ground and then the start's nearness break
## ties); the view faces whichever of eight headings stays in the biome longest over the view's reach.
static func biome_view(out: TerrainOutput, biome: StringName, view: String) -> Dictionary:
	var res: BiomeMap.Result = out.biome_map
	var none: Dictionary = {"pos": Vector3.ZERO, "look": Vector3.FORWARD, "found": false, "weight": 0.0}
	if res == null or not res.ids.has(biome) or not BIOME_VIEWS.has(view):
		return none
	var h: TerrainGrid = out.height
	var eye: float = float((BIOME_VIEWS[view] as Array)[0])
	var reach: float = float((BIOME_VIEWS[view] as Array)[1])
	var start: Vector3 = DiveTerrain.sub_start(out)
	var best: Vector2i = Vector2i(-1, -1)
	var best_score: float = -INF
	var best_w: float = 0.0
	var edge: int = mini(BIOME_EDGE_CELLS, mini(h.nx, h.nz) / 4)
	for j: int in range(edge, h.nz - edge):
		for i: int in range(edge, h.nx - edge):
			if res.weight_of(i, j, biome) < 0.5:
				continue
			var w: float = 0.0
			for dj: int in range(-1, 2):
				for di: int in range(-1, 2):
					w += res.weight_of(i + di, j + dj, biome)
			w /= 9.0
			var at: Vector2 = h.cell_to_world(i, j)
			var score: float = w - 0.001 * BiomeMap.slope_deg(h, i, j) - 1.0e-6 * Vector2(at.x - start.x, at.y - start.z).length()
			if score > best_score:
				best_score = score
				best = Vector2i(i, j)
				best_w = w
	if best.x < 0:
		return none
	var at: Vector2 = h.cell_to_world(best.x, best.y)
	var heading: Vector2 = Vector2(0.0, -1.0)
	var heading_score: float = -INF
	for k: int in range(8):
		var dir: Vector2 = Vector2.from_angle(TAU * k / 8.0)
		var s: float = 0.0
		var step: float = maxf(h.cell_m, reach / 8.0)
		var d: float = step
		while d <= maxf(reach, 40.0):
			var c: Vector2i = h.world_to_cell(at.x + dir.x * d, at.y + dir.y * d)
			if h.in_bounds(c.x, c.y):
				s += res.weight_of(c.x, c.y, biome)
			d += step
		if s > heading_score + 0.001:
			heading_score = s
			heading = dir
	var ground: float = h.sample(at.x, at.y)
	var ahead: Vector2 = at + heading * reach
	return {
		"pos": Vector3(at.x, ground + eye, at.y),
		"look": Vector3(ahead.x, h.sample(ahead.x, ahead.y), ahead.y),
		"found": true, "weight": best_w,
	}


static func _outside_spec(dir: String) -> Dictionary:
	var dirs: Dictionary = {
		"bow": Vector3(0, 0.15, -1), "forward": Vector3(0, 0.15, -1), "stern": Vector3(0, 0.15, 1), "aft": Vector3(0, 0.15, 1),
		"port": Vector3(-1, 0.15, 0), "starboard": Vector3(1, 0.15, 0), "top": Vector3(0, 1, 0.01), "bottom": Vector3(0, -1, 0.01),
	}
	if not dirs.has(dir) and dir != "up":
		return {}
	var centre: Vector3 = Vector3(0, SubLayout.hull_centre_y(), 0)
	if dir == "up":
		# Clear water beside the hull at its centre height, looking straight up at the surface and sky.
		var side: Vector3 = centre + Vector3(30.0, 0.0, 0.0)
		return {"pos": side, "look": side + Vector3.UP, "fov": 60.0}
	var pos: Vector3 = centre + (dirs[dir] as Vector3).normalized() * OUTSIDE_DISTANCE_M
	return {"pos": pos, "look": centre, "fov": 60.0}


static func _layout_cameras() -> Array:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(LAYOUT_PATH))
	if parsed is Dictionary:
		return (parsed as Dictionary).get("cameras", []) as Array
	return []


static func _find_camera(cams: Array, id: String) -> Dictionary:
	for c: Variant in cams:
		if (c as Dictionary).get("id", "") == id:
			return c as Dictionary
	return {}


static func _to_interior(a: Array) -> Vector3:
	return SubLayout.to_interior(Vector3(float(a[0]), float(a[1]), float(a[2])))


## "Forward+ (Mesa llvmpipe ...)" for captions and logs.
static func renderer_label() -> String:
	var method: String = String(RenderingServer.get_current_rendering_method())
	return "%s on %s" % [method, RenderingServer.get_video_adapter_name()]


func _ready() -> void:
	var cfg: Dictionary = parse_args(OS.get_cmdline_user_args())
	var errors: Array[String] = cfg["errors"]
	if not errors.is_empty():
		for e: String in errors:
			printerr("[shot] " + e)
		printerr("[shot] cameras: " + ", ".join(camera_names()))
		_quit(2)
		return
	print("[shot] renderer: ", renderer_label())
	var size: Vector2i = cfg["size"]
	get_window().size = size
	DevSettings.night = String(cfg["light"]) == "night"
	DevSettings.no_creatures = bool(cfg["no_creatures"])
	_game = GAME_SCENE.instantiate() as Game
	# Build the terrain on this thread, as headless runs do: a rendered run would otherwise start it on a worker
	# behind the loading screen (#1808), and the shot would capture the loading screen, or quit mid-job and abort.
	_game.async_start = false
	add_child(_game)
	_game.start_session()
	(_game.get_node("World/Apex") as ApexMonster).set_active(false)
	_apply_lamps(String(cfg["lamps"]))
	_cam = Camera3D.new()
	_game.add_child(_cam)
	_run(cfg)


## Force the sub's external lamp (the headlight) on or off; "" leaves it to the pilot switches. The switch node is
## stopped so it does not overwrite the choice every frame.
func _apply_lamps(mode: String) -> void:
	if mode == "":
		return
	var light: Light3D = _game.get_node_or_null("Interior/Lights/Headlight") as Light3D
	if light == null:
		printerr("[shot] no headlight found for --lamps")
		return
	for n: Node in _game.find_children("*", "HeadlightSwitch", true, false):
		n.process_mode = Node.PROCESS_MODE_DISABLED
	light.visible = mode == "on"


func _run(cfg: Dictionary) -> void:
	var spec: Dictionary = camera_spec(String(cfg["camera"]))
	if spec.has("biome"):
		await _run_biome(cfg, StringName(spec["biome"]), float(spec["fov"]))
		return
	if spec.has("bank"):
		if not _place_bank_camera(String(spec["bank"])):
			_quit(1)
			return
		spec = {"pos": _cam.position, "look": _bank_look, "fov": spec["fov"]}
	if spec.has("formation"):
		if not _place_formation_camera(spec.has("chasm")):
			_quit(1)
			return
		spec = {"pos": _cam.position, "look": _bank_look, "fov": spec["fov"]}
		await _await_formations()
	if float(cfg["floor"]) > 0.0:
		_floor_height = float(cfg["floor"])
		_floor_out = DiveTerrain.output(_game.site_seed)
		if _floor_out == null:
			printerr("[shot] no terrain for seed %d (--floor)" % _game.site_seed)
			_quit(1)
			return
	var pos: Vector3 = spec["pos"]
	_cam.fov = float(spec["fov"])
	_cam.near = 0.02
	_cam.position = pos
	var look: Vector3 = spec["look"]
	var up: Vector3 = Vector3.FORWARD if absf((look - pos).normalized().y) > 0.99 else Vector3.UP
	_cam.look_at_from_position(pos, look, up)
	var shots: Array[Image] = []
	var depths: Array = cfg["depths"]
	var t0: int = Time.get_ticks_msec()
	for d: Variant in depths:
		_depth = float(d)
		if _floor_out != null:
			var f: Dictionary = floor_view(_floor_out, _depth, _floor_height, DiveTerrain.sub_start(_floor_out))
			_bank_sub = f["pos"]
			_banked = true
			print("[shot] floor at depth %.0f m: ground %.1f m, sub at x=%.0f z=%.0f" % [_depth, -float(f["ground"]), _bank_sub.x, _bank_sub.z])
		for i: int in range(int(cfg["frames"])):
			_pin()
			await RenderingServer.frame_post_draw
		var img: Image = get_viewport().get_texture().get_image()
		shots.append(img)
		print("[shot] depth %.0f m: %d ms total" % [_depth, Time.get_ticks_msec() - t0])
	var out_path: String = String(cfg["out"])
	if out_path == "":
		out_path = "res://shot.png"
	var final: Image = shots[0]
	if bool(cfg["sheet"]):
		final = await _sheet(shots, depths, String(cfg["camera"]), String(cfg["light"]))
	var err: Error = final.save_png(out_path)
	print("[shot] wrote %s (%s)" % [out_path, error_string(err)])
	# A shot with no creatures finishes while the terrain's worker jobs are still running, and quitting under them aborts
	# the engine at shutdown: wait them out (the PNG is already written), and give anything else a moment.
	await get_tree().create_timer(QUIT_GRACE_S).timeout
	_quit(0 if err == OK else 1)


## The `biome_<id>` cameras: one shot per view, on the finished detail ground, tiled with captions when there are several.
func _run_biome(cfg: Dictionary, biome: StringName, fov: float) -> void:
	var out: TerrainOutput = DiveTerrain.output(_game.site_seed)
	if out == null:
		printerr("[shot] no terrain for seed %d" % _game.site_seed)
		_quit(1)
		return
	var t0: int = Time.get_ticks_msec()
	# Every detail tile, so the view stands on the 2 m ground with its decoration wherever the biome lies.
	_game.site.finish_detail()
	print("[shot] detail ground built in %d ms" % (Time.get_ticks_msec() - t0))
	_cam.fov = fov
	_cam.near = 0.02
	_cam.far = 400.0
	var views: Array = cfg["views"]
	var shots: Array[Image] = []
	var captions: Array[String] = []
	for view: Variant in views:
		var v: Dictionary = biome_view(out, biome, String(view))
		if not bool(v["found"]):
			printerr("[shot] seed %d has no %s ground" % [_game.site_seed, biome])
			_quit(1)
			return
		var pos: Vector3 = v["pos"]
		var look: Vector3 = v["look"]
		var flat: Vector3 = Vector3(look.x - pos.x, 0.0, look.z - pos.z).normalized()
		_bank_sub = pos - flat * BIOME_SUB_BEHIND_M + Vector3(0.0, BIOME_SUB_ABOVE_M, 0.0)
		_banked = true
		# Turn the sub to the view and pitch it so its headlight lands on the target.
		var aim: Vector3 = look - _bank_sub
		_sub_angles = Vector3(atan2(aim.y, Vector2(aim.x, aim.z).length()), atan2(-aim.x, -aim.z), 0.0)
		_depth = -_bank_sub.y
		var sub_t: Transform3D = Transform3D(Basis.from_euler(_sub_angles), _bank_sub)
		var cam_t: Transform3D = Transform3D(Basis.looking_at(look - pos, Vector3.UP), pos)
		_cam.transform = sub_t.affine_inverse() * cam_t
		var ground: float = pos.y - float((BIOME_VIEWS[String(view)] as Array)[0])
		print("[shot] %s %s at x=%.0f z=%.0f, ground %.1f m down, weight %.2f" % [biome, view, pos.x, pos.z, -ground, float(v["weight"])])
		var frames: int = int(cfg["frames"])
		for i: int in range(frames):
			_pin()
			if i == frames / 2:
				_game.site.finish_decoration()
			await RenderingServer.frame_post_draw
		shots.append(get_viewport().get_texture().get_image())
		captions.append("%s, %s, ground %.0f m" % [String(cfg["camera"]), view, -ground])
	var out_path: String = String(cfg["out"])
	if out_path == "":
		out_path = "res://shot.png"
	var final: Image = shots[0]
	if shots.size() > 1:
		final = await _sheet_captioned(shots, captions)
	var err: Error = final.save_png(out_path)
	print("[shot] wrote %s (%s)" % [out_path, error_string(err)])
	await get_tree().create_timer(QUIT_GRACE_S).timeout
	_quit(0 if err == OK else 1)


## Puts the camera out in front of a formation ([method formation_view]), or over a chasm ([method chasm_view]), with
## the sub behind it; false if the map has none.
func _place_formation_camera(chasm: bool = false) -> bool:
	var out: TerrainOutput = DiveTerrain.output(_game.site_seed)
	if out == null:
		printerr("[shot] no terrain for seed %d (try another --seed)" % _game.site_seed)
		return false
	var v: Dictionary = chasm_view(out) if chasm else formation_view(out)
	if not bool(v["found"]):
		printerr("[shot] seed %d has no %s (try another --seed)" % [_game.site_seed,
				"chasm wall with a rim cap" if chasm else "rock formation"])
		return false
	_place_world_camera(v["pos"] as Vector3, v["look"] as Vector3, chasm)
	print("[shot] formation at x=%.0f z=%.0f" % [(v["look"] as Vector3).x, (v["look"] as Vector3).z])
	return true


## Waits (up to [constant FORMATION_WAIT_S]) until the site's formations near the sub are built.
func _await_formations() -> void:
	var t0: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < FORMATION_WAIT_S * 1000.0:
		_pin()
		await get_tree().process_frame
		var st: RockFormationStream = _game.site.formations if _game.site != null else null
		if st != null and st.built_count() > 0 and st.pending_count() == 0:
			print("[shot] formations: %d stretches built in %d ms" % [st.built_count(), Time.get_ticks_msec() - t0])
			return
	printerr("[shot] the formations were not all built in %.0f s" % FORMATION_WAIT_S)


## Puts the sub BANK_SUB_BEHIND_M behind a world camera at [param pos] looking at [param look] (world space), and the
## camera in the interior frame. With [param aim] the sub turns and pitches so its headlight lands on [param look] (for
## ground too deep for daylight).
func _place_world_camera(pos: Vector3, look: Vector3, aim: bool = false) -> void:
	var back: Vector3 = (pos - look)
	back.y = 0.0
	back = back.normalized()
	_bank_sub = pos + back * BANK_SUB_BEHIND_M
	_banked = true
	_depth = -_bank_sub.y
	if aim:
		var to: Vector3 = look - _bank_sub
		_sub_angles = Vector3(atan2(to.y, Vector2(to.x, to.z).length()), atan2(-to.x, -to.z), 0.0)
	var inv: Transform3D = Transform3D(Basis.from_euler(_sub_angles), _bank_sub).affine_inverse()
	_cam.position = inv * pos
	_bank_look = inv * look


## Puts the sub BANK_SUB_BEHIND_M behind a world camera on the bank and sets `_bank_world`/`_bank_look`; false if the
## terrain has no shallow ground (the log says to try another seed).
func _place_bank_camera(which: String) -> bool:
	var out: TerrainOutput = DiveTerrain.output(_game.site_seed)
	if out == null:
		printerr("[shot] no terrain for seed %d (try another --seed)" % _game.site_seed)
		return false
	var v: Dictionary = bank_view(out, which)
	if not bool(v["found"]):
		printerr("[shot] seed %d has no shallow ground (try another --seed)" % _game.site_seed)
		return false
	var pos: Vector3 = v["pos"]
	var look: Vector3 = v["look"]
	# The camera is in the interior frame: the world point less the sub's position (the sub is held level).
	_place_world_camera(pos, look)
	print("[shot] bank %s at x=%.0f z=%.0f, ground %.0f m" % [which, pos.x, pos.z, pos.y - BANK_EYE_M])
	return true


## Hold the sub at the depth with neutral ballast: the physics model would otherwise drift between frames.
func _pin() -> void:
	var c: SubController = _game.get_node("SubController") as SubController
	c.model.position = _bank_sub if _banked else Vector3(0.0, -_depth, 0.0)
	c.model.velocity = Vector3.ZERO
	c.model.angles = _sub_angles
	c.model.angular_velocity = Vector3.ZERO
	c.model.tank_water_t = c.model.tank_capacity_t * 0.5
	_cam.current = true


## Tile the shots left to right, each under a caption saying camera, depth, light and the renderer.
func _sheet(shots: Array[Image], depths: Array, camera: String, light: String) -> Image:
	var captions: Array[String] = []
	for i: int in range(shots.size()):
		captions.append("%s, %.0f m, %s" % [camera, float(depths[i]), light])
	return await _sheet_captioned(shots, captions)


## Tile the shots left to right, each under its caption and the renderer.
func _sheet_captioned(shots: Array[Image], captions: Array[String]) -> Image:
	var w: int = shots[0].get_width()
	var h: int = shots[0].get_height()
	var vp: SubViewport = SubViewport.new()
	vp.size = Vector2i(w * shots.size(), h + CAPTION_HEIGHT)
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var bg: ColorRect = ColorRect.new()
	bg.color = Color(0.08, 0.08, 0.08)
	bg.size = Vector2(vp.size)
	vp.add_child(bg)
	for i: int in range(shots.size()):
		var tr: TextureRect = TextureRect.new()
		tr.texture = ImageTexture.create_from_image(shots[i])
		tr.position = Vector2(i * w, CAPTION_HEIGHT)
		vp.add_child(tr)
		var label: Label = Label.new()
		label.text = "%s\n%s" % [captions[i], renderer_label()]
		label.position = Vector2(i * w + 8, 4)
		label.add_theme_font_size_override(&"font_size", 16)
		vp.add_child(label)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img: Image = vp.get_texture().get_image()
	vp.queue_free()
	return img


## Quit once the terrain's worker jobs are done: the engine stops its script threads before the scene tree's exit
## notifications run, so a job still running at shutdown aborts it ([method TerrainSite.drain_all]).
func _quit(code: int) -> void:
	var site: TerrainSite = _game.site if _game != null else null
	if site != null and site.formations != null:
		print("[shot] formation jobs still running at quit: %d stretches, cells %s" % [site.formations.pending_count(),
				"busy" if site.formations._cells_busy() else "idle"])
	TerrainSite.drain_all(get_tree())
	get_tree().quit(code)

