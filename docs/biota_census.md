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

## Sunlit and twilight tuning (#1741)

The reef biome began at 60 m, so no sunlit ground was ever reef and the sunlit targets had "no sample". `assets/biomes/reef.tres` now starts at 3 m, which also widens twilight reef (more fish groups there). Coral densities were cut and clustered harder (brain 0.25, staghorn 0.2, table and pillar 0.1; clustering 0.65 to 0.75) so cover comes in patches rather than the 250 props in view the old densities gave on a wide bank; the clownfish rose to 0.008 to reach three to five fish groups. Measured with `--extent=1400 --step=60`:

| Seed | Sunlit reef points | Coral cover | Fish groups | Turtle or shark | Twilight fish groups |
| --- | --- | --- | --- | --- | --- |
| 31 (default), no bank | 1 to 3 | 15 | 0 (missed) | 0 | 3.9 (met) |
| 11 | 37 | 165 | 3.6 | 0.0 | 2.6 |
| 17 | 22 | 110 | 3.9 | 0.2 | 2.8 |

The default seed's shallows are a thin sliver, with one to three reef sample points: coral cover is met but the fish groups there are not, and tuning the fish up to catch them breaks seeds 11 and 17. `tests/unit/test_biota_shallow_bands.gd` guards the sunlit targets on seeds 11 and 17 (which have real banks) and the twilight targets on all three. Shots: `docs/shots/m25_41/`.

### Seed 31 gets a bank (#2047)

`DiveTerrain.dive_rules(seed)` keeps exactly one shallow bank for the seeds in `BANK_SEEDS` (31), so the default seed has a real sunlit reef: 37 sunlit reef points, coral cover 163, turtle or shark 0.6, twilight fish groups 3.7, all met. A view fully over reef holds 8 to 10 fish groups, where seeds 11 and 17 have a thin, partly covered strip (about 4), so the sunlit reef **fish groups target is widened from 3 to 5 to 3 to 10** in `view_targets.tres`. Densities are unchanged. `test_biota_shallow_bands.gd` now guards the sunlit and twilight targets on all of 31, 11 and 17.

### Natural shallows (#2311)

The dive no longer has banks or the shallow remap: a shallow terrace, a long ramp up to it and a grade across the map make the shallows (`DiveTerrain.dive_rules`). Seed 31's bank is gone with the rest. The ramp puts much more ground in the twilight band, most of it away from the densest reef, so twilight fish groups fell to 1.6 on seed 31. The three fish that count in both bands were raised: herring school 0.005 to 0.009, blue tang 0.006 to 0.0085, angelfish 0.003 to 0.0045. Measured with `--extent=1400 --step=60`:

| Seed | Sunlit reef points | Sunlit fish groups | Twilight fish groups |
| --- | --- | --- | --- |
| 31 (default) | 30 | 8.8 | 2.9 |
| 11 | 49 | 8.0 | 3.8 |
| 3 | 9 | 6.1 | 3.6 |
| 32 | 13 | 3.1 | 4.0 |
| 13 | 85 | 6.6 | 5.1 (over) |

Seeds differ by about a factor of two, which is as wide as the old twilight target (2 to 4), so one density could not meet it everywhere. The twilight **fish groups target is widened from 2 to 4 to 2 to 6** in `view_targets.tres`, which covers every seed measured (2 to 5 would still miss seed 13). Seed 17 is not viable under the new rules; `test_biota_shallow_bands.gd` guards 31, 11, 3 and 13.
