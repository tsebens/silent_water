# Station Lab

An editor plugin for generated stations (`docs/station_generation.md`). It adds a **Station Lab** tab beside 2D, 3D and Script, enabled in Project Settings, Plugins. It runs the same recipe, terrain and siting the game will, on the same Resources, so what you tune here is what a dive gets.

## Layout

- **Left:** the **Rules** file (from `assets/station_gen/rules/`) and the **Crew**, the **First** seed and the **Count** (up to 12), then **Run**, **Next seeds** (the next block of seeds, run), **Re-site**, **Save slices** and **Edit siting rules** (opens `assets/station_gen/siting.tres` in the Inspector). Under them, the legend and the **Counts** over the seeds shown.
- **Right:** one top-down view per seed, three to a row.

**Run** generates terrain for every seed not already cached (several seconds a try, four seeds at a time on worker threads), then sites the station. A seed's terrain retries as a dive does: the seed, then up to five seeds derived from it, until one passes the terrain's gates; a seed's line says when it took more than one try. Terrain is cached per seed for as long as the tab is open, under a key made from the station's site entry, so changing the crew or the rules' footprint generates afresh, while editing the siting rules re-sites every seed at once on the terrain it has.

## Reading a view

| Mark | Meaning |
| --- | --- |
| Caption | The seed and the ladder rung reached, or where and why the trial stopped |
| Circle | The site the terrain chose |
| Filled box | A structure on a pad and slab; its label is the slot and the floor height |
| Hatched box | A structure on stilts |
| Dashed box in the structure's colour | A cantilever's overhang |
| Green dashed box | A dock's approach |
| Lines | Tunnels, straight from socket to socket: solid when required, dashed when optional, red when longer than allowed |
| Blue tint | Within reach of the feature the dock prefers (the chasm) |
| Contours | Every 2 m |

Colours by kind: habitat yellow, lab cyan, maintenance aluminium, dock orange, reactor red, compact violet (palette swatches, `site_drawing.gd`).

## Saved slices

**Save slices** writes the terrain round every sited seed's site to `tests/fixtures/station_sites/<class>_seed<N>.tres` (`TerrainSlice`), pinned at the rung siting reached. The unit tests (`tests/unit/test_station_slices.gd`) site the station on each, with no terrain generated, and fail when a slice reaches another rung. Saving refuses a slice when siting on it would differ from siting on the full terrain. Save a few varied seeds (first try, retries, the lower rungs when they turn up) rather than many: each costs a test a second or more of siting.

## Seed runs

For more seeds than the tab shows, run headless:

```
godot --headless --path . --script tools/station_runs.gd -- --seeds=1-40 [--crew=10] [--rules=res://assets/station_gen/rules/research.tres] [--threads=4] [--terrain-tries=6] [--out=build/station_runs.md]
```

It prints one line per seed and the counts: outcomes, where terrain stopped, how many terrain seeds were tried, the rung reached, rejections by reason and times. `--save-slices` saves a slice of every sited seed, as the button does. `--repin-slices` (alone) sites every saved slice again and pins the rung it reaches now: run it after a deliberate change to the library or the siting rules.

## Code

- `src/station_gen/station_trial.gd`: one trial and the tally (shared with the seed runs).
- `src/station_gen/terrain_slice.gd`: saved terrain slices, the fixed test sites.
- `addons/station_lab/lab_model.gd`: inputs, the run on worker threads, the terrain cache, re-siting.
- `addons/station_lab/site_drawing.gd`: what a view draws, in world metres (tested).
- `addons/station_lab/site_view.gd`, `lab_panel.gd`, `plugin.gd`: the UI.
- `tests/station_lab_shot.tscn`: renders the panel to a PNG under Xvfb.
