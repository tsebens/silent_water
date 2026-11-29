class_name DecorationRegistry
extends RefCounted
## Every [DecorationDef] under a folder, found by scanning it (subfolders included). Files that are not
## DecorationDefs are ignored. Nothing here names an asset: adding a file adds an entry.

const DEFAULT_DIR: String = "res://assets/decorations"

var _defs: Array[DecorationDef] = []


## Loads the registry from [param dir].
static func load_dir(dir: String = DEFAULT_DIR) -> DecorationRegistry:
	var reg: DecorationRegistry = DecorationRegistry.new()
	reg._scan(dir)
	reg._defs.sort_custom(func(a: DecorationDef, b: DecorationDef) -> bool: return String(a.id) < String(b.id))
	return reg


func entries() -> Array[DecorationDef]:
	return _defs


## Entries that fit a place. [param depth] is metres below the surface; abiotic entries ignore it.
func find(biome: StringName, landform: StringName, slope_deg: float, depth: float) -> Array[DecorationDef]:
	var out: Array[DecorationDef] = []
	for d: DecorationDef in _defs:
		if d.fits(biome, landform, slope_deg, depth):
			out.append(d)
	return out


func _scan(dir: String) -> void:
	var da: DirAccess = DirAccess.open(dir)
	if da == null:
		return
	for sub: String in da.get_directories():
		_scan(dir.path_join(sub))
	for f: String in da.get_files():
		# Exported builds list resources as "<name>.remap".
		var name: String = f.trim_suffix(".remap")
		if not (name.ends_with(".tres") or name.ends_with(".res")):
			continue
		var res: Resource = ResourceLoader.load(dir.path_join(name))
		if res is DecorationDef:
			_defs.append(res)
