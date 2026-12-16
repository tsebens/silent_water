extends SceneTree
## The shell library into the structure library (M32.7, docs/station_generation.md, "Offline work"): reads every
## `<id>.station.json` that `tools/structure_kit/shells.py build` wrote under `assets/models/facilities/station_shells/`
## and makes each a [StructureDef] in `library.tres`, replacing the entry of the same id. Entries no shell replaces
## are kept (a footprint-only placeholder for a kind with no shell yet); `--prune` drops them.
##
##   godot --headless --path . --script tools/station_shells.gd -- [--prune]
##
## Run `tools/station_fit.gd -- --write` after it: the fit table is the shells'. `shells.py build` runs both.

const LIBRARY_PATH: String = "res://assets/station_gen/library.tres"
const SHELLS_DIR: String = "res://assets/models/facilities/station_shells"


func _init() -> void:
	var prune: bool = OS.get_cmdline_user_args().has("--prune")
	var lib: StructureLibrary = load(LIBRARY_PATH)
	var made: Dictionary = {}
	for folder: String in DirAccess.get_directories_at(SHELLS_DIR):
		var path: String = "%s/%s/%s.station.json" % [SHELLS_DIR, folder, folder]
		if not FileAccess.file_exists(path):
			continue
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not data is Dictionary:
			printerr("%s: not a JSON object" % path)
			quit(1)
			return
		var def: StructureDef = from_record(data as Dictionary, "%s/%s/%s.glb" % [SHELLS_DIR, folder, folder])
		var problems: PackedStringArray = def.problems()
		if not problems.is_empty():
			printerr("%s:\n  %s" % [path, "\n  ".join(problems)])
			quit(1)
			return
		made[def.id] = def
	var out: Array[StructureDef] = []
	for s: StructureDef in lib.structures:
		if made.has(s.id):
			var def: StructureDef = made[s.id]
			def.layouts = s.layouts
			out.append(def)
			made.erase(s.id)
			print("replaced %s" % s.id)
		elif prune:
			print("dropped %s (no shell)" % s.id)
		else:
			out.append(s)
			print("kept %s (footprint only: no shell)" % s.id)
	var ids: Array = made.keys()
	ids.sort()
	for id: StringName in ids:
		out.append(made[id])
		print("added %s" % id)
	lib.structures = out
	var err: Error = ResourceSaver.save(lib, LIBRARY_PATH)
	print("wrote %s: %s" % [LIBRARY_PATH, error_string(err)])
	quit(0 if err == OK else 1)


## A [StructureDef] from one shell record (`shells.py`, `definition()`), its model at [param model_path].
static func from_record(d: Dictionary, model_path: String) -> StructureDef:
	var def: StructureDef = StructureDef.new()
	def.id = StringName(d.get("id", ""))
	def.kind = StringName(d.get("kind", ""))
	def.size_cells = _vec(d.get("size_cells", [0, 0]))
	def.levels = int(d.get("levels", 1))
	def.support = StringName(d.get("support", "ground"))
	def.overhang_cells = int(d.get("overhang_cells", 0))
	def.stilt_max_m = float(d.get("stilt_max_m", 8.0))
	var tags: Array[StringName] = []
	for t: Variant in d.get("site_tags", []):
		tags.append(StringName(t))
	def.site_tags = tags
	var r: Array = d.get("interior", [0, 0, 0, 0])
	def.interior = Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3]))
	def.level_height_m = float(d.get("level_height_m", 3.0))
	def.model = model_path
	var sockets: Array[StructureSocket] = []
	for s: Variant in d.get("sockets", []):
		var sd: Dictionary = s
		var sock: StructureSocket = StructureSocket.new()
		sock.id = StringName(sd.get("id", ""))
		sock.kind = StringName(sd.get("kind", ""))
		sock.cell = _vec(sd.get("cell", [0, 0]))
		sock.facing = int(sd.get("facing", 0))
		sock.level = int(sd.get("level", 0))
		sockets.append(sock)
	def.sockets = sockets
	return def


static func _vec(a: Variant) -> Vector2i:
	var v: Array = a
	return Vector2i(int(v[0]), int(v[1]))
