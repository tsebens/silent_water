class_name NetworkBinding
extends Resource
## Binds one bought junction work item to a real line or breaker.

enum Kind { SPLICE_BREAK, RESET_BREAKER, REPLACE_BREAKER }

## Id of the work item in the dive composition.
@export var work_id: StringName = &""
@export var kind: Kind = Kind.SPLICE_BREAK
@export var line_id: int = -1
## Junction holding the breaker, or -1 for a splice.
@export var junction_id: int = -1


## Canonical text of every field, for the record digest.
func canonical() -> String:
	return "B|%s|%d|%d|%d" % [work_id, kind, line_id, junction_id]
