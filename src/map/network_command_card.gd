class_name NetworkCommandCard
extends RefCounted
## The text of the map table's command card: the selected network site's commands, numbered for the number
## keys, or the reason they cannot be used right now. Pure formatting; the table owns the selection.

const MAX_COMMANDS: int = 9


## Card text for [param site_id], read from [param commands]. Empty when nothing is selected.
static func text(site_id: Variant, commands: NetworkCommands) -> String:
	if site_id == null:
		return ""
	var title: String = str(site_id).replace("_", " ").to_upper()
	if commands == null:
		return "%s\nNO COMMANDS" % title
	var list: Array[Dictionary] = commands.commands_of(site_id)
	if list.is_empty():
		return "%s\nNO COMMANDS" % title
	var a: NetworkCommands.Availability = commands.availability(site_id)
	var lines: PackedStringArray = PackedStringArray([title])
	for i: int in range(mini(list.size(), MAX_COMMANDS)):
		lines.append("%d  %s" % [i + 1, String(list[i]["label"])])
	if a != NetworkCommands.Availability.OK:
		lines.append(NetworkCommands.availability_text(a))
	return "\n".join(lines)


## Command id for number key [param n] (1-based) of [param site_id], or &"" when there is none.
static func command_for_number(site_id: Variant, commands: NetworkCommands, n: int) -> StringName:
	if site_id == null or commands == null or n < 1 or n > MAX_COMMANDS:
		return &""
	var list: Array[Dictionary] = commands.commands_of(site_id)
	if n > list.size():
		return &""
	return StringName(list[n - 1]["id"])
