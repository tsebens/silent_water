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
