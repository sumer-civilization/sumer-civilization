# SUMER: River of Decrees — working notes

Godot 4.5 (`Forward+`, GDScript) project at the repository root. Design spec: `docs/GAME_DESIGN_DOCUMENT.md`.

## Commands

```bash
tools/test.sh                # headless test suite (tests/test_*.gd); optional name filter argument
tools/shot.sh "" out.png 40  # render the main scene with the real renderer, save a screenshot after 40 frames
tools/shot.sh res://tests/visual/foo.tscn out.png 40 --days=200 --speed=4
```

- `tools/shot.sh` uses `xvfb-run` and the lavapipe software Vulkan driver when there is no display/GPU. Software rendering is slow (roughly 0.1–1 s per frame); keep frame counts low.
- Extra args after the frame count reach the game via `OS.get_cmdline_user_args()`. `DevCapture` (autoload) understands `--shot= --frames= --speed= --days=`; `world_root.gd` understands `--seed=`.
- Checks that need autoloads / the scene tree live in `tests/scenes/` and run as scenes: `godot --headless --path . res://tests/scenes/save_manager_check.tscn`.
- Put throwaway screenshots in `.shots/` (git-ignored).
- The Godot binary is `godot` on PATH (override with `GODOT_BIN`).

## Architecture

- `scripts/sim/` — pure simulation (RefCounted, no nodes, no autoload references). `game_sim.gd` is the campaign: one `step_day()` = one in-game day. Deterministic for a seed; everything serialises through `to_dict()/from_dict()`.
- `scripts/autoload/` — `SimClock` (pause/1×/2×/4×, 4 ticks/s, 3 ticks/day, 360 days/year), `CampaignState` (owns `sim`, steps it each day), `InputActions` (all key bindings), `SaveManager` (JSON slots in `user://saves/`, F5/F9, yearly autosave; loading reloads the world scene), `DevCapture`.
- `scripts/world/` — 3D views of the sim. `world_root.gd` builds the scene tree in code; `world_space.gd` holds the tile ↔ world conventions.
- `scripts/voxel/` — procedural voxel model builder and models (no external art assets).
- `scripts/ui/` — HUD and modals (`game_ui.gd` is the entry point).
- `data/*.json` — data-driven content, loaded through `scripts/sim/content_db.gd`.
- `tests/` — headless tests (`extends "res://tests/test_case.gd"`), visual demo scenes in `tests/visual/`.

## Conventions

- Static typing everywhere practical. Tabs for indentation. No `class_name`: reference other scripts with `const Foo := preload("res://path/foo.gd")` (the global class cache is only rebuilt by the editor/import step, preload always works headlessly). Avoid cyclic preloads; type a back-reference loosely instead (`var sim`).
- Sim code never touches nodes, autoloads, `Time`, or unseeded randomness. Use `sim.rng`.
- Views never mutate sim fields directly; they call `GameSim` methods and react to its signals / `grid.changed`.
- Build scene trees in code (`_ready()` / `setup()`), not hand-written `.tscn` node trees. A `.tscn` should be a root node plus a script.
- Player-facing numbers and tuning values belong in `data/*.json` where reasonable.
- Colours come from the GDD palette (section 5.2): mudbrick `#C89258/#9A6338`, lapis `#1D3E8A/#3B6FD4`, silt-teal `#2E6F73/#4FA3A5`, barley-green `#6E8F3D/#A8B84E`, salt-crust `#E8DFCE`, bronze-gold `#D9A441`, bitumen `#161310/#1F1B17`.

## World-space conventions (`scripts/world/world_space.gd`)

- Tile `(x, y)` → world X `[x, x+1]`, Z `[y, y+1]`, +Y up. Grid is 64 × 64; x grows east, y grows south.
- Ground surface of elevation `e` (0..5) is at `Y = e * 0.5`.
- River / flood surface is at `Y = grid.flood_level * 0.5` (`flood_level` is in elevation units; base level −0.25). A tile is submerged when `flood_level > elevation`.
- Building models: 8 voxels per tile (voxel = 0.125), origin at the centre of the footprint on the ground, front facing +Z at `rot = 0`; `rot` is quarter turns clockwise seen from above.

## Modifier keys (`sim.mod(key)`)

Sources (deity, decrees, techs, events) register dictionaries with `sim.set_modifier_source(id, {...})`. Keys ending in `_mult` multiply (default 1.0); all other keys add (default 0.0).

| Key | Meaning |
| :-- | :-- |
| `salinity_rate_mult` | soil salinization speed |
| `barley_yield_mult` | farm output |
| `ration_mult` | barley eaten per citizen |
| `kiln_output_mult`, `bitumen_output_mult`, `bronze_output_mult`, `insight_rate_mult`, `silver_income_mult` | production of each good |
| `construction_speed_mult` | building / ziggurat tier construction |
| `building_cost_mult`, `canal_cost_mult`, `ziggurat_cost_mult`, `ark_cost_mult` | costs |
| `river_level_mult` | Euphrates flow (drought, seasons are separate) |
| `river_flow_add` | flat flow added at the river (0–100 scale) |
| `max_canal_elevation_add` | extra elevation canals can reach (Shaduf Lifts) |
| `trade_yield_mult` | Dilmun / Elam trade returns |
| `devotion_gain_mult`, `monument_devotion_mult` | devotion gains |
| `unrest_base_add`, `devotion_base_add` | permanent offsets to the civic equilibrium |
| `unrest_gain_mult` | unrest growth |
| `rampart_defense_mult`, `phalanx_defense_mult`, `hero_power_mult`, `raid_spoils_mult`, `expedition_reward_mult`, `infirmary_recovery_mult` | military / expeditions |
| `omen_years` | years of advance warning for droughts and floods |

## Effects blocks

Petitions, decrees, techs and events express outcomes as data consumed by `sim.apply_effects()`:

```json
{ "resources": {"barley": -50}, "devotion": 5, "unrest": -3, "population": 10,
  "flags": {"spared_umma_refugees": true},
  "modifiers": {"decree_corvee": {"kiln_output_mult": 1.25, "unrest_base_add": 12}},
  "notice": "short HUD message", "chronicle": "line for the Clay Chronicle" }
```
