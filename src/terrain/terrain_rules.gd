class_name TerrainRules
extends Resource
## Every tunable of the terrain stages, grouped as the Terrain Lab plugin shows them.

@export var landform: LandformRules = LandformRules.new()
@export var erosion: ErosionRules = ErosionRules.new()
@export var shallow: ShallowRules = ShallowRules.new()
@export var feature: FeatureRules = FeatureRules.new()
@export var landform_class: LandformClassRules = LandformClassRules.new()
@export var layout: LayoutRules = LayoutRules.new()
@export var gate: GateRules = GateRules.new()
@export var detail: DetailRules = DetailRules.new()
## Cliff faces that carry a carved rock formation (M36).
@export var formation: RockFormationRules = RockFormationRules.new()
