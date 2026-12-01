@tool
class_name RoleSurface
extends Resource
## Surface detail for a [WorldRoleMaterial]: greyscale detail, normal and roughness textures, projected triplanar in
## the mesh's rest-pose space. Many roles share one surface. Textures are greyscale (or a normal map); colour still
## comes only from palette swatches.

## Greyscale; multiplies the albedo.
@export var detail: Texture2D
@export var normal: Texture2D
@export var roughness: Texture2D
## Greyscale mask for a role's `pattern` (texture and product modes): its value blends the swatch toward the pattern swatch.
@export var mask: Texture2D
## Metres per texture repeat.
@export_range(0.001, 100.0, 0.001, "or_greater") var tiling: float = 1.0
@export_range(0.0, 1.0) var detail_strength: float = 1.0
@export_range(0.0, 2.0) var normal_strength: float = 1.0
@export_range(0.0, 1.0) var roughness_strength: float = 1.0

## Rest-pose axis a directional pattern runs along (scales point tailward, fibres run along a frond). NONE projects the
## maps unrotated.
enum Direction { NONE, POS_X, NEG_X, POS_Y, NEG_Y, POS_Z, NEG_Z }

## The texture's +V follows this axis on each projection plane.
@export var orientation: Direction = Direction.NONE


## The rest-pose axis for [member orientation], or the zero vector for NONE.
func orientation_axis() -> Vector3:
	match orientation:
		Direction.POS_X: return Vector3.RIGHT
		Direction.NEG_X: return Vector3.LEFT
		Direction.POS_Y: return Vector3.UP
		Direction.NEG_Y: return Vector3.DOWN
		Direction.POS_Z: return Vector3.BACK
		Direction.NEG_Z: return Vector3.FORWARD
	return Vector3.ZERO
