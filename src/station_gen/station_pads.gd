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
## - A tunnel (M32.5) gets cuts along its run: squares as wide as the tunnel, each cut to the kit's clearance below
##   the lowest floor over it, so the floor never meets ground the macro height missed.
##
## Each blends back to the natural ground over [member SitingRules.pad_blend_m]. The program keeps the floor in whole
## centimetres, so the levels are the same everywhere.


## The stamps for [param program]: its structures in order, then its tunnels. A structure the library does not know
## is skipped.
static func stamps(program: StationProgram, library: StructureLibrary, siting: SitingRules) -> Array[TerrainStamp]:
	var out: Array[TerrainStamp] = []
	if program == null:
		return out
	for p: StationProgram.Placed in program.structures:
		var def: StructureDef = library.structure(p.structure)
		if def != null:
			out.append_array(structure_stamps(def, Vector2(p.cell) * StationProgram.GRID_M, p.turns, p.base_cm / 100.0,
				p.pad, siting))
	var kit: TunnelKit = siting.kit()
	for t: StationProgram.Tunnel in program.tunnels:
		out.append_array(tunnel_stamps(t, kit, siting.pad_blend_m))
	return out


## The pads under one structure [param def] centred at [param c] turned [param turns] with its floor at
## [param floor_y]: on a [param pad], a level pad under its support a slab below the floor (and a cut under any
## overhang); on stilts, a cut keeping the ground clear below its floor.
static func structure_stamps(def: StructureDef, c: Vector2, turns: int, floor_y: float, pad: bool,
		siting: SitingRules) -> Array[TerrainStamp]:
	var out: Array[TerrainStamp] = []
	if pad:
		var level: float = floor_y - siting.slab_m
		var support: Rect2 = StationSiter.support_rect(def, c, turns).grow(siting.pad_margin_m)
		out.append(TerrainStamp.make(support, level, true, siting.pad_blend_m))
		var overhang: Rect2 = StationSiter.overhang_rect(def, c, turns)
		if overhang.has_area():
			out.append(TerrainStamp.make(overhang, level, false, siting.pad_blend_m))
	else:
		var rect: Rect2 = StationSiter.footprint_rect(def, c, turns)
		out.append(TerrainStamp.make(rect, floor_y - siting.stilt_clearance_m, false, siting.pad_blend_m))
	return out


## Cuts along [param tunnel]: a square [member TunnelKit.width_m] wide every half width along its centre line, cut to
## the tunnel's underside below the lowest floor over it, so the ground clears the inside of a tunnel that has sunk into
## it ([method TunnelKit.sink]).
static func tunnel_stamps(tunnel: StationProgram.Tunnel, kit: TunnelKit, blend_m: float) -> Array[TerrainStamp]:
	var out: Array[TerrainStamp] = []
	var path: TunnelPath = tunnel.path()
	var length: float = path.length()
	if length <= 0.0:
		return out
	var step: float = kit.width_m * 0.5
	var half: Vector2 = Vector2(kit.width_m, kit.width_m) * 0.5
	var pieces: int = maxi(1, ceili(length / step))
	for k: int in range(pieces + 1):
		var d: float = length * k / pieces
		var d0: float = maxf(0.0, d - step * 0.5)
		var d1: float = minf(length, d + step * 0.5)
		var lowest: float = minf(path.floor_at(d0), path.floor_at(d1))
		for n: Vector2 in path.knots:
			if n.x >= d0 and n.x <= d1:
				lowest = minf(lowest, n.y)
		var at: Vector2 = path.pose(d)[0]
		out.append(TerrainStamp.make(Rect2(at - half, half * 2.0), lowest - kit.slab_m, false, blend_m))
	return out
