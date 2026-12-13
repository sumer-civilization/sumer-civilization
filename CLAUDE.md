# SUMER: River of Decrees — working notes

Godot 4.5 (`Forward+`, GDScript) project at the repository root. Design spec: `docs/GAME_DESIGN_DOCUMENT.md`.

## Commands

```bash
tools/test.sh                # headless test suite (tests/test_*.gd); optional name filter argument
tools/shot.sh "" out.png 40  # render the main scene with the real renderer, save a screenshot after 40 frames
tools/shot.sh res://tests/visual/foo.tscn out.png 40 --days=200 --speed=4
```

- `tools/shot.sh` uses `xvfb-run` and the lavapipe software Vulkan driver when there is no display/GPU. Software rendering is slow (roughly 0.1–1 s per frame); keep frame counts low.
- Extra args after the frame count reach the game via `OS.get_cmdline_user_args()`. `DevCapture` (autoload) understands `--shot= --frames= --speed= --days=` and switches the yearly autosave off for the run.
- The main scene is the menu (`scenes/main_menu.tscn`). With `--shot=` (unless `--menu` is also given) or `--skip-menu` it starts a campaign at once and enters `scenes/world_basin.tscn`; `--seed= --deity= --map=` choose the campaign (parsed by `scripts/ui/ui_session.gd`).
- Checks that need autoloads / the scene tree live in `tests/scenes/` and run as scenes: `godot --headless --path . res://tests/scenes/save_manager_check.tscn` (also `king_list_check`, `menu_skip_check`).
- `--ruler` together with `--days=N` lets the scripted test ruler (`tests/test_economy_town.gd`) build a town first, for populated screenshots: `tools/shot.sh "" .shots/town.png 40 --days=2160 --ruler`.
- Demo scenes with their own user args: `tests/visual/world_demo.tscn` (terrain, water, moods, lenses), `deluge_demo.tscn` (flood stages, `--stage=N`), `models_demo.tscn` (voxel gallery, `--city`, `--night`), `citizens_demo.tscn` (villagers, moods, `--bench=`), `ui_demo.tscn` and `menu_demo.tscn` (`--state=...`), and `tests/visual/map_preview.gd` (headless map PNGs).
- Balance harness: `godot --headless --path . --script res://tests/visual/balance_run.gd -- <args>` plays whole campaigns with scripted rulers (`tests/visual/balance_ruler.gd`) and prints tables.
- Put throwaway screenshots in `.shots/` (git-ignored).
- The Godot binary is `godot` on PATH (override with `GODOT_BIN`).

## Architecture

- `scripts/sim/` — pure simulation (RefCounted, no nodes, no autoload references). `game_sim.gd` is the campaign: one `step_day()` = one in-game day. Deterministic for a seed; everything serialises through `to_dict()/from_dict()`.
  - Daily order in `step_day()`: story subsystems (`timeline`, `decrees`, `techs`, `region`, `military`, `narrative`; each has `on_new_campaign(sim)`, `on_day(sim)`, `to_dict()`, `from_dict()`) → river level and hydrology → salinity → construction → workforce → production → upkeep → rations and population → storage (caps, spoilage) → Great Barge → rates → civic meters → flooding → defeat checks.
  - Helpers with static functions taking `sim`: `workforce.gd`, `construction.gd`, `economy.gd`, `civic.gd`, `storage.gd` (capacity, spoilage, overflow), `economy_upkeep.gd` (building / canal / army upkeep, disrepair, desertion), `economy_advice.gd` (`placement_warning`, `canal_dry_reason`), `ark.gd` (the `great_barge` building: built on a river bank, provisioned and launched through `building_actions()` / `perform_building_action()`, which sets `flags["ark_launched"]`); `hydrology.gd` and `map_generator.gd` work on a `BasinGrid`.
  - Story: `narrative_director.gd` (Court Petitions), `decrees.gd`, `techs.gd`, `campaign_timeline.gd` (acts, events, Deluge, endings), `deities.gd`, `conditions.gd` (shared conditions / extended effects for all content).
  - Military: `military.gd` (roster, training, wounded, city defence; roster counts are units, `soldiers_total()` is men), `combat_resolver.gd` (pure four-phase battle), `story_raid.gd` (story raids, delegates to the military). Detached escorts leave `sim.population` and come back through `return_detachment()`.
  - Region: `region.gd` with `region_data.gd`, `region_contracts.gd`, `rival_raids.gd`, `expedition_rules.gd` (rival cities, relations, Clay Contracts, voyages and expeditions).
  - Subsystems reach the sim only through its public methods; they never preload `game_sim.gd` (it preloads them).
- `scripts/autoload/` — `SimClock` (pause/1×/2×/4×, 4 ticks/s, 3 ticks/day, 360 days/year), `CampaignState` (owns `sim`, steps it each day), `InputActions` (all key bindings), `SaveManager` (JSON slots in `user://saves/`, F5/F9, silent yearly autosave; loading reloads the world scene), `KingList` (finished reigns in `user://king_list.json`), `DevCapture`, `AudioDirector` (buses, one-shot pool, hooks onto sim / UI / atmosphere signals; volumes in `user://settings.cfg`).
- `scripts/audio/` — procedural sound: `synth.gd` (buffers), `sound_table.gd` (every sound id and its level), `sound_recipes.gd` / `sound_bank.gd` (rendering on a background thread), generative `music_*`, `ambience_*`. Nothing is synthesised on the Dummy audio driver unless `--audio-synth` is passed. Soundboard and wav export: `tests/visual/audio_demo.tscn` (`--export=.shots/audio`).
- `scripts/world/` — 3D views of the sim. `world_root.gd` builds the scene tree in code; `world_space.gd` holds the tile ↔ world conventions. `citizen_view.gd` (MultiMesh villagers, garrison, `traffic_view.gd` river barges) is cosmetic; its testable logic is in `citizen_logic.gd` / `traffic_logic.gd`.
- `scripts/voxel/` — procedural voxel model builder and models (no external art assets).
- `scripts/ui/` — HUD and modals (`game_ui.gd` is the entry point; `ui_theme.gd` holds the theme, `clay_modal.gd` the reusable narrative modal). Building and tool hotkeys are defined next to their dock entries in `build_dock.gd`; global bindings live in `InputActions`. Strategy screens (`decree_book.gd` F1, `edubba_screen.gd` F2, `chronicle_screen.gd` F3, `muster_screen.gd` F4 with `battle_stele.gd`, `region_screen.gd` F6 with `region_map.gd` / `diplomacy_panel.gd` / `dispatch_panel.gd`, `system_menu.gd` F10 / Esc) share `screen_panel.gd` and `pause_lock.gd`; `main_menu.gd`, `new_reign_flow.gd`, `stele_screen.gd` and `king_list_screen.gd` cover the campaign start and end.
- `data/*.json` — data-driven content, loaded through `scripts/sim/content_db.gd`: `buildings`, `balance` (economy tuning, including `storage`, `upkeep`, `ark` and `warnings` sections), `units` (army and combat tuning), `region` (cities, contracts, destinations), `deities`, `decrees`, `techs`, `events` (timeline, acts, endings, Deluge curve), `petitions/*.json`. `tests/test_content.gd` validates every key, id and flag reference, so new content keys must be registered in `conditions.gd`.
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

## Hydrology rules (`scripts/sim/hydrology.gd`)

- River tiles carry `clamp(100 * river_level + flow_add, 0, 100)`. Canal flow loses 1.5 per tile from the intake (floor 1 on any wet tile).
- Water never climbs. Each wet tile has a head: river = `sim.max_canal_elevation()` (2, +1 with Shaduf Lifts); a wet canal tile = its own elevation. Water enters canal tile B from wet neighbour A only when `elevation(B) <= head(A)`. Consequence: a canal that starts on elevation 0-1 marsh can never reach the elevation-2 terraces. Intakes for terrace irrigation must be dug where elevation-2 land touches the river ("cut banks"; `MapGenerator.river_frontage(grid, 2)` lists them). A dug canal that stays dry is the player-visible symptom, so tooltips should say why.
- Moisture: channel tiles = their flow; land within Chebyshev distance 3 of a wet channel gets 100 / 60 / 30 % of its flow, downhill or level only (a canal irrigates land at or below its own elevation, the river irrigates elevation <= 1). Submerged tiles are 100.
- Salinity per year by farm mode: Intensive +0.025, Balanced +0.010 (multiplied by `drainage_salinity_mult` when a wet canal lies within distance 2; that key is 1.0 until Deep Drainage Channels is researched), Fallow -0.080 (quarter rate when dry), idle land -0.005. Positive rates scale with `(0.5 + 0.5 * moisture / 100)` and `salinity_rate_mult`.
- Seasonal river level: peak 1.25 on day 105, low 0.80 on day 285, mean 1.0.

## Modifier keys (`sim.mod(key)`)

Sources (deity, decrees, techs, events) register dictionaries with `sim.set_modifier_source(id, {...})`. Keys ending in `_mult` multiply (default 1.0); all other keys add (default 0.0).

| Key | Meaning |
| :-- | :-- |
| `salinity_rate_mult` | soil salinization speed |
| `drainage_salinity_mult` | salinization kept by Balanced fields within 2 tiles of a wet canal (0.1 with deep drains) |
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

Extended keys handled by `conditions.gd` include `raid` (story battle spec), `relations` (`{"ur": -15, "downstream": 5}`) and `contract` (`{city, kind, days, free}`); conditions include `min_relation` / `max_relation` and `contracts_all` / `contracts_none` (`"kish:non_aggression"`).
