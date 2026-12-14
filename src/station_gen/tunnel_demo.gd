extends Node3D
## A hand-laid tunnel built by [TunnelBuilder] on the demo stage (M32.15, #2457): out of a port, up a ramp to a
## 90 degree bend, a ramp to a shaft, down a ramp through two 45 degree bends and out at the far port. The stage's
## floor is the ground, so the tunnel stands on stilts wherever it rises off it.

const KIT: TunnelKit = preload("res://assets/station_gen/tunnel_kit.tres")


func _ready() -> void:
	add_child(TunnelBuilder.build(demo_tunnel(), KIT, func(_at: Vector2) -> float: return 0.0))


## The demo's route: waypoints in metres and floors in centimetres, as the router would lay them for the kit.
static func demo_tunnel() -> StationProgram.Tunnel:
	var t: StationProgram.Tunnel = StationProgram.Tunnel.new()
	t.a_slot = &"demo_a"
	t.b_slot = &"demo_b"
	var pts: Array[Vector2] = [Vector2(0, 0), Vector2(0, -2), Vector2(0, -14), Vector2(12, -14), Vector2(12, -14),
		Vector2(20, -14), Vector2(24, -18), Vector2(34, -18), Vector2(36, -18)]
	var floors: Array[int] = [40, 40, 140, 230, 530, 475, 435, 345, 345]
	for k: int in range(pts.size()):
		var c: Vector2i = Vector2i((pts[k] / StationProgram.GRID_M).round())
		t.path.append(c.x)
		t.path.append(c.y)
		t.floors_cm.append(floors[k])
	return t
