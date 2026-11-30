class_name LandformClassRules
extends Resource
## Parameters of the landform class map ([LandformClasses]): how far each cell looks and how flat is flat.

## How far a cell looks along each of the eight directions, in metres (rounded to whole cells, at least one).
@export var scale_m: float = 100.0
## A direction counts as higher or lower than the cell only when the mean of its highest and lowest line-of-sight
## angles is beyond this many degrees; anything inside it is level.
@export_range(0.0, 45.0, 0.1) var flat_deg: float = 3.0
