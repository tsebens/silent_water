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
	var kit: TunnelKit = siting.kit()
	for t: StationProgram.Tunnel in program.tunnels:
		out.append_array(tunnel_stamps(t, kit, siting.pad_blend_m))
	return out


## Cuts along [param tunnel]: a square [member TunnelKit.width_m] wide every half width along each run, cut to
## [member TunnelKit.clearance_m] below the lowest floor over it.
static func tunnel_stamps(tunnel: StationProgram.Tunnel, kit: TunnelKit, blend_m: float) -> Array[TerrainStamp]:
	var out: Array[TerrainStamp] = []
	var pts: PackedVector2Array = tunnel.points()
	var step: float = kit.width_m * 0.5
	var half: Vector2 = Vector2(kit.width_m, kit.width_m) * 0.5
	for i: int in range(1, mini(pts.size(), tunnel.floors_cm.size())):
		var a: Vector2 = pts[i - 1]
		var b: Vector2 = pts[i]
		var run: float = a.distance_to(b)
		if run <= 0.0:
			continue
		var fa: float = tunnel.floors_cm[i - 1] / 100.0
		var fb: float = tunnel.floors_cm[i] / 100.0
		var pieces: int = maxi(1, ceili(run / step))
		for k: int in range(pieces + 1):
			var t0: float = maxf(0.0, (k - 0.5) / pieces)
			var t1: float = minf(1.0, (k + 0.5) / pieces)
			var lowest: float = minf(lerpf(fa, fb, t0), lerpf(fa, fb, t1))
			var at: Vector2 = a.lerp(b, float(k) / pieces)
			out.append(TerrainStamp.make(Rect2(at - half, half * 2.0), lowest - kit.clearance_m, false, blend_m))
	return out
