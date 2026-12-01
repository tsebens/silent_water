extends TestCase
## The hologram has no back panel: the table keeps only its floating labels.

const GAME_SCENE: PackedScene = preload("res://src/game/game.tscn")

var game: Game


func before_each() -> void:
	game = GAME_SCENE.instantiate() as Game
	runner.add_child(game)
	game.start_session()


func after_each() -> void:
	game.end_session()
	game.free()


func test_no_panel_on_the_table_or_the_pilot_disc() -> void:
	var table: HoloMap = game.get_node("Interior/Stations/Maps/MapTable/TableHolo") as HoloMap
	var pilot: HoloMap = game.get_node("Interior/Stations/Maps/PilotHolo") as HoloMap
	expect(table.find_child("BackPanel", true, false) == null, "table has no back panel")
	expect(pilot.find_child("BackPanel", true, false) == null, "pilot has no back panel")
	for h: HoloMap in [table, pilot]:
		for prop: Dictionary in h.get_property_list():
			var n: String = str(prop["name"])
			expect(n != "back_panel" and not n.begins_with("panel_"), "no %s property" % n)


func test_the_table_keeps_its_labels_and_the_pilot_has_none() -> void:
	var table: HoloMap = game.get_node("Interior/Stations/Maps/MapTable/TableHolo") as HoloMap
	var pilot: HoloMap = game.get_node("Interior/Stations/Maps/PilotHolo") as HoloMap
	expect(table.readout_label() != null, "table readout")
	expect(table.command_card_label() != null, "table command card")
	expect(pilot.readout_label() == null and pilot.command_card_label() == null, "pilot has no labels")
