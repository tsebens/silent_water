class_name TerrainNoise
extends RefCounted
## Seeded 2D gradient noise: fBm and ridged, wavelengths in metres. Deterministic for a seed. Wraps
## FastNoiseLite, whose Perlin differs from the prototype's in detail but not in character.

var _fbm: FastNoiseLite = FastNoiseLite.new()
var _ridged: FastNoiseLite = FastNoiseLite.new()
var seed_value: int = 0


func _init(p_seed: int = 0, wavelength_m: float = 1000.0, octaves: int = 4, gain: float = 0.5) -> void:
	seed_value = p_seed
	for pair: Array in [[_fbm, FastNoiseLite.FRACTAL_FBM], [_ridged, FastNoiseLite.FRACTAL_RIDGED]]:
		var f: FastNoiseLite = pair[0]
		f.seed = p_seed
		f.noise_type = FastNoiseLite.TYPE_PERLIN
		f.frequency = 1.0 / wavelength_m
		f.fractal_octaves = octaves
		f.fractal_gain = gain
		f.fractal_lacunarity = 2.0


## Fractal noise in about [-1, 1].
func fbm(x: float, z: float) -> float:
	return _fbm.get_noise_2d(x, z)


## Ridged noise in about [-1, 1] (sharp crests).
func ridged(x: float, z: float) -> float:
	return _ridged.get_noise_2d(x, z)


## fBm sampled at every cell of a grid shaped like [param grid], returned as a new grid.
func fbm_grid(grid: TerrainGrid) -> TerrainGrid:
	var out: TerrainGrid = TerrainGrid.create(grid.nx, grid.nz, grid.cell_m)
	for j: int in range(grid.nz):
		for i: int in range(grid.nx):
			out.data[j * grid.nx + i] = _fbm.get_noise_2d(grid.x_of(i), grid.z_of(j))
	return out
