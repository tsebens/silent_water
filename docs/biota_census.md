# Biota census

A headless census of the life in a typical view from the sub, set against written targets per depth band and biome (#1737, concept #1722). It tunes nothing: it measures, so a density change can be checked against the targets by re-running it.

## Run it

```
godot --headless --script tools/biota_census.gd -- [--seeds=31,11] [--view=100] [--extent=300] [--step=100]
```

- `--seeds` comma list of dive seeds (default: `DiveTerrain.DEFAULT_SEED`, 31). A seed the generator rejects prints a warning; its census is still printed but is not a viable dive, so do not use it as a baseline.
- `--view` distance in metres counted from each sample point (default: `view_distance_m` in the targets, 100 m).
- `--extent`, `--step` the sample points are a lattice `step` metres apart out to `extent` metres from the start, on ground at least 5 m deep.

A run takes about 10 s per seed (the terrain generation).

## How it counts

At each sample point the census places everything the `Decorator` would place around it, as the site does, and counts what lies within the view distance **and** within the entry's own draw radius (`DecorationDef.radius_or`, 100 m by default), since that is what the player sees. Props are counted per entry; each spawner is one **group** (a fish school, a jelly, a lone shark), and the creatures in it are its `creature_count`. The point's band is that of the seabed depth under it (`assets/biota/depth_bands.tres`), and its biome is the dominant one there. Pelagic life placed at its own depth is not modelled yet; spawners count as placed.

## The targets

`assets/biota/view_targets.tres` (a `ViewTargets` with `ViewTarget` entries). Each names a band, optionally a biome, a metric (`PROPS` cover or `GROUPS`), the entry ids counted (empty: all of that kind) and a `min_count` to `max_count` range (`-1`: no upper limit). Add a target by adding a sub-resource; nothing in code names an asset.

## How to read it

The first half of the output is per sample point: its position, seabed depth, band and biome, then each target that applies with the count, the wanted range and `met` or `missed`. The second half is per target: the mean count over the sample points in that band and biome, how many of those points were in range, and the verdict `MET` or `MISSED` (mean in range). `no sample` means no sample point had that band and biome, which on a seed whose seabed starts at 64 m includes everything sunlit. Raise `--extent` or try another seed to reach it.

## Dim and dark tuning (#1740)

Densities are points per 100 m² (`PlacementSampler`), so a 100 m view (about 314 units) holds `density × 314` places before the biome and slope gates. The brittle star and sea cucumber densities were set far too low (0.0006, 0.0005: one group in five views); they are now 0.04 and 0.03. The "brittle stars and cucumbers" target counts **groups** (they are spawners), not props. Lanternfish and anglerfish were raised a little (0.005, 0.002). Viable seeds measured: 31 (default), 11 and 2; `tests/unit/test_biota_deep_bands.gd` guards the default seed.
