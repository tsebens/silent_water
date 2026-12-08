extends Node3D
## Review demo for the Tripo-route hard suit: keys 1 to 4 switch the crew slot, which swaps the role behind the arm
## band (the suit's colours all come from palette roles). Camera keys come from DemoCamera.

@onready var suit: HardSuitTripo = $HardSuitTripo as HardSuitTripo


func _unhandled_key_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	var slot: int = key.keycode - KEY_0
	if slot >= 1 and slot <= 4:
		suit.set_crew_slot(slot)
