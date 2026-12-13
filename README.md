# SUMER: River of Decrees

A singleplayer, narrative-driven hydraulic city-builder and survival strategy game set in historical-mythic Early Bronze Age Mesopotamia—built in **Godot 4** with a real-time **3D Voxel Diorama** aesthetic.

## Running the game

Requires [Godot 4.5](https://godotengine.org/download) or newer (standard build, no C#). There are no external art or audio assets: models, terrain, icons, UI, sound effects and music are generated in code.

```bash
godot --path .
```

or open `project.godot` in the editor and press F5. The first launch imports the bundled fonts.

### Controls

| Input | Action |
| :-- | :-- |
| W A S D / arrows | Pan the camera |
| Z / X, middle-drag | Orbit |
| Mouse wheel, + / − | Zoom |
| Space, 1 / 2 / 3 | Pause, game speed 1× / 2× / 4× |
| Q, C, G, F, M, Delete | Inspect, dig canal, sluice gate, fill canal, farming mode, demolish |
| Letter and digit keys shown in the build dock | Select a building |
| R, Esc | Rotate the ghost, cancel the tool / close the top screen |
| H, E | Hydrology lens, elevation lens |
| F1, F2, F3 | Book of Royal Decrees, Edubba (research), Clay Chronicle |
| F4, F6, F10 | Muster (army), Region (diplomacy, trade, expeditions), system menu |
| F5, F9 | Quick save, quick load |

### Playing

Pick a patron deity and a valley, then keep the city fed: dig canals from the river to the terraces, sow barley, and house the refugees who arrive. Water never climbs, so a canal for the elevation-2 terraces must start where that terrace touches the river. Intensive farming salts the soil; rotate, fallow, or research drainage. The campaign runs 40 in-game years in four acts and ends with the Great Deluge, which a ruler survives on a seven-tier ziggurat built on high ground or aboard the Great Barge.

## Development

```bash
tools/test.sh                                         # headless test suite
tools/shot.sh "" .shots/town.png 40 --days=2160 --ruler   # screenshot of a scripted year-7 town
```

`CLAUDE.md` describes the architecture, conventions and the remaining commands.

## Documentation

- **[Game Design Document (v2.0 — Godot 4 Singleplayer)](docs/GAME_DESIGN_DOCUMENT.md)** — Complete specification covering Vision, Godot 4 `Forward+` & 3D Voxel architecture, Hydrology & Soil Salinization mechanics, Devotion/Unrest & Royal Decrees, 4-Act Campaign culminating in the Seven-Day Great Deluge, Art & Audio direction, and Implementation Roadmap.

## Concept Art

- [City-State 3D Voxel Diorama](docs/assets/concept-city-diorama.png)
- [Two-Rivers Basin & Expedition Map](docs/assets/concept-world-map.png)
- [Characters, Units & Mythic Roster](docs/assets/concept-characters-sukkal.png)
