extends Node3D
## A hand-laid tunnel built by [TunnelBuilder] on the demo stage (M32.15, #2457; physical rules, M32.18, #2466): out of
## a port, up a ramp round a quarter turn at the kit's turn radius, a shaft on the straight after it, then down a ramp
## through an S-bend and out at the far port. The stage's floor is the ground, so the tunnel stands on stilts wherever
## it rises off it.

const KIT: TunnelKit = preload("res://assets/station_gen/tunnel_kit.tres")


func _ready() -> void:
	add_child(TunnelBuilder.build(demo_tunnel(), KIT, func(_at: Vector2) -> float: return 0.0))


## The demo's route as the router would lay it for the kit: plan vertices, the turn radius and the floor's knots.
static func demo_tunnel() -> StationProgram.Tunnel:
	var t: StationProgram.Tunnel = StationProgram.Tunnel.new()
	t.a_slot = &"demo_a"
	t.b_slot = &"demo_b"
	var vertices: PackedVector2Array = PackedVector2Array([Vector2(0, 0), Vector2(0, -16), Vector2(20, -16),
		Vector2(26, -22), Vector2(40, -22)])
	var length: float = TunnelPath.make(vertices, KIT.turn_radius_m, PackedVector2Array()).length()
	var port: float = KIT.port_run_m
	var shaft: float = 25.0
	var hl: float = KIT.shaft_length_m * 0.5
	var knots: PackedVector2Array = PackedVector2Array([Vector2(0.0, 0.4), Vector2(port, 0.4), Vector2(19.0, 2.4),
		Vector2(shaft, 2.4), Vector2(shaft, 5.9), Vector2(shaft + hl, 5.9), Vector2(length - port, 3.6),
		Vector2(length, 3.6)])
	t.set_geometry(vertices, KIT.turn_radius_m, knots)
	return t
