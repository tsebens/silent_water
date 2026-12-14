class_name StationPads
extends RefCounted
## The late pads of a sited station (docs/station_generation.md, "Meeting the ground", M32.4): what the terrain is
## stamped with after siting, made from the station program alone, so every peer stamps the same ground.
##
## - A structure on a slab gets a pad: the ground under its supported part, and [member SitingRules.pad_margin_m]
##   past it, is cut and filled to the slab's underside. A cantilever's overhang is only cut to it.
## - A structure on stilts gets no pad: the ground under its footprint is only cut, to the stilts' clearance below
##   its floor, so detail the siter's coarse grid missed never pokes through the floor.
##
## Each blends back to the natural ground over [member SitingRules.pad_blend_m]. The program keeps the floor in whole
## centimetres, so the levels are the same everywhere.


## The stamps for [param program], in its structure order. A structure the library does not know is skipped.
static func stamps(program: StationProgram, library: StructureLibrary, siting: SitingRules) -> Array[TerrainStamp]:
	var out: Array[TerrainStamp] = []
	if program == null:
		return out
	for p: StationProgram.Placed in program.structures:
		var def: StructureDef = library.structure(p.structure)
		if def == null:
			continue
		var c: Vector2 = Vector2(p.cell) * StationProgram.GRID_M
		var floor_y: float = p.base_cm / 100.0
		if p.pad:
			var level: float = floor_y - siting.slab_m
			var support: Rect2 = StationSiter.support_rect(def, c, p.turns).grow(siting.pad_margin_m)
			out.append(TerrainStamp.make(support, level, true, siting.pad_blend_m))
			var overhang: Rect2 = StationSiter.overhang_rect(def, c, p.turns)
			if overhang.has_area():
				out.append(TerrainStamp.make(overhang, level, false, siting.pad_blend_m))
		else:
			var rect: Rect2 = StationSiter.footprint_rect(def, c, p.turns)
			out.append(TerrainStamp.make(rect, floor_y - siting.stilt_clearance_m, false, siting.pad_blend_m))
	return out
