# SUMER: River of Decrees
## Game Design Document (GDD) — v2.0 (Singleplayer Desktop — Godot 4)

> **Repository:** `sumer-civilization`  
> **Genre:** Singleplayer Narrative Hydraulic City-Builder & Strategy (*Frostpunk* meets *Pharaoh* in Bronze Age Mesopotamia)  
> **Setting:** Historical-Mythic Early Bronze Age Sumer (c. 2900–2350 BCE)  
> **Visual Style:** Real-Time 3D Voxel Diorama ("Sun-Baked Clay, Lapis & Gold")  
> **Engine & Platform:** Godot 4 (`Forward+` / Metal & Vulkan) — Desktop (macOS, Windows, Linux)  

---

## Table of Contents

1. [Executive Vision & Core Pillars](#1-executive-vision--core-pillars)
2. [Godot 4 Technical Architecture](#2-godot-4-technical-architecture)
   - [2.1 Engine Stack & Scene Tree Architecture](#21-engine-stack--scene-tree-architecture)
   - [2.2 Decoupled Simulation Loop & Grid Hydrology](#22-decoupled-simulation-loop--grid-hydrology)
   - [2.3 3D Voxel Asset & Shader Pipeline](#23-3d-voxel-asset--shader-pipeline)
   - [2.4 Save System & Data-Driven Content](#24-save-system--data-driven-content)
3. [Gameplay Specification](#3-gameplay-specification)
   - [3.1 Core Loop & Real-Time-With-Pause Pacing](#31-core-loop--real-time-with-pause-pacing)
   - [3.2 Civic Tension: Devotion & Unrest + Royal Decrees](#32-civic-tension-devotion--unrest--royal-decrees)
   - [3.3 Economy, Workforce & Soil Salinization](#33-economy-workforce--soil-salinization)
   - [3.4 City Districts, Buildings & Edubba Tech Tree](#34-city-districts-buildings--edubba-tech-tree)
   - [3.5 Military Defense, Expeditions & Combat Rules](#35-military-defense-expeditions--combat-rules)
   - [3.6 Rival City-States & Clay Contract Diplomacy](#36-rival-city-states--clay-contract-diplomacy)
4. [Storytelling, World Building & Map Design](#4-storytelling-world-building--map-design)
   - [4.1 Opening Sequence & Patron Deities](#41-opening-sequence--patron-deities)
   - [4.2 Dual-Layer Narrative Architecture](#42-dual-layer-narrative-architecture)
   - [4.3 Local 3D Basin Map & Regional Expedition Map](#43-local-3d-basin-map--regional-expedition-map)
   - [4.4 Four-Act Campaign & Major World Events](#44-four-act-campaign--major-world-events)
5. [Theme, 3D Voxel Art Direction & Audio](#5-theme-3d-voxel-art-direction--audio)
   - [5.1 Real-Time 3D Voxel Aesthetic & Lighting](#51-real-time-3d-voxel-aesthetic--lighting)
   - [5.2 Color Palette & Tactile UI/UX](#52-color-palette--tactile-uiux)
   - [5.3 Character, Citizen & Mythic Roster](#53-character-citizen--mythic-roster)
   - [5.4 Key Scenes & Atmospheric Progression](#54-key-scenes--atmospheric-progression)
   - [5.5 Audio & Soundscape Direction](#55-audio--soundscape-direction)
6. [Godot 4 Implementation Roadmap](#6-godot-4-implementation-roadmap)

---

## 1. Executive Vision & Core Pillars

### 1.1 Elevator Pitch
**SUMER: River of Decrees** is a singleplayer, narrative-driven hydraulic city-builder and survival strategy game set in historical-mythic Bronze Age Mesopotamia. Starting from a fragile reed-and-mudbrick settlement on a bend of the Euphrates, you dig irrigation canals, balance bountiful barley harvests against creeping **soil salinization**, import copper and tin from Dilmun and Elam to forge bronze, judge agonizing **Court Petitions**, and hold off rival Sumerian city-states.

Every campaign unfolds across **four dramatic acts (40 in-game years / ~3–6 hours)** culminating in the **Seven-Day Great Deluge**—where rising 3D floodwaters physically submerge your lower terraces as you race to complete either a sky-piercing **Tier-7 Great Ziggurat (Etemenanki)** or **Ziusudra's Great Barge (Ark)** to save your people and the sacred *Me* decrees of civilization.

### 1.2 Reference Touchstones
- ***Frostpunk*:** Moral law-making (*Royal Decrees*), escalating environmental catastrophe (*Salinization → Drought → Great Deluge*), and civic survival tension (*Devotion vs. Unrest*).
- ***Pharaoh* / *Against the Storm*:** Deep river-floodplain logistics, fertile-vs-arid tile engineering, caravan trade dependencies, and replayable scenario variety via Patron Deities.
- ***Kingdoms and Castles* / *Dorfromantik*:** Warm, tactile, sunlit **3D voxel diorama** readability with real shadows, animated water, and miniature living citizens.

### 1.3 Five Design Pillars

| Pillar | Definition | Player Experience |
| :--- | :--- | :--- |
| **1. Living Hydraulic Engineering** | Water flows physically down-elevation from the Euphrates through canals and sluice gates; over-irrigating causes visible white **soil salinization**. | You literally *sculpt* your city's survival—digging, draining, fallowing, and defending your waterways. |
| **2. Moral & Mythic Storytelling** | Every law you carve into clay (*Royal Decrees*) and every **Court Petition** brought by your NPC Vizier (*Sukkal*) shapes your city's fate and ending chronicle. | Strategy decisions carry human weight—will you starve the marshes to feed the Ziggurat builders? |
| **3. Tactile 3D Voxel Craft (Godot 4)** | Real-time 3D voxel geometry with warm directional golden-hour sunlight, soft shadows, animated turquoise water shaders, and physically rising 3D floodwaters. | Every building feels like a sunlit handcrafted bronze-age miniature come alive. |
| **4. Real-Time With Pause (Zero Wait Chores)** | Pure singleplayer desktop pacing (`Pause`, `1×`, `2×`, `4×` speed). No artificial wait timers, no server ops, no external AI players. | 100% focused on crisp decisions, crisis triage, and dramatic momentum. |
| **5. Unforgettable 4-Act Climax** | The Great Deluge isn't a text popup—water physically rises tier-by-tier across your 3D city map during Act IV, forcing real-time evacuation to high ground. | Every playthrough tells a complete, shareable mythic tragedy or triumph etched onto your *Sumerian King List*. |

---

## 2. Godot 4 Technical Architecture

### 2.1 Engine Stack & Scene Tree Architecture

*Sumer* is built natively in **Godot 4.3+** using **GDScript** (clean, fast iteration, native signals, static typing) and Godot's **Forward+** renderer (Metal on macOS, Vulkan on Windows/Linux) for crisp directional shadows, SSAO, volumetric golden-hour haze, and custom water/weather shaders.

```mermaid
flowchart TB
    subgraph Autoloads["Godot Autoload Singletons"]
        CLOCK["SimClock\n(Pause / 1x / 2x / 4x Fixed Step)"]
        STATE["CampaignState\n(Resources, Devotion, Unrest,\nYear/Act, Laws, Techs)"]
        EVENTS["NarrativeDirector\n(Court Petitions, 4-Act Triggers,\nRival Diplomacy, Chronicle)"]
        AUDIO["AudioDirector\n(Dynamic Sumerian Lyre,\nRiver Ambience, Storm Layers)"]
        SAVES["SaveManager\n(JSON/Resource Snapshots)"]
    end

    subgraph WorldScene["Main3D World Scene (Node3D)"]
        CAM["IsometricCameraRig\n(360° Orbit, Smooth Zoom,\nEdge/WASD Pan, Tilt-Shift)"]
        ENV["AtmosphereController\n(DirectionalLight3D Sun/Storm,\nWorldEnvironment, Rain Particles)"]
        TERRAIN["VoxelBasinGrid\n(GridMap / Chunked Voxel Mesh,\nElevation 0..5, Salinity Overlay)"]
        WATER["HydraulicWaterPlane\n(Custom Water Shader +\nAct IV Rising Flood Level)"]
        BLDGS["BuildingManager\n(3D Voxel District Scenes,\nDynamic Ziggurat Tiers 1..7)"]
        AGENTS["CitizenAndArmyLayer\n(MultiMeshInstance3D Haulers,\nBarges, Phalanxes, Torches)"]
    end

    subgraph UILayer["CanvasLayer HUD & Overlays"]
        HUD["TopClayLedgerHUD\n(Resources, Speed, Devotion/Unrest)"]
        BUILD["BuildAndHydrologyDock\n(District Picker, Canal Tool, Fallow)"]
        MODALS["Narrative & Strategy Modals\n(Court Petitions, Book of Decrees,\nRegional Expedition Map, Stele Replay)"]
    end

    CLOCK --> STATE
    CLOCK --> TERRAIN
    CLOCK --> EVENTS
    STATE --> HUD
    STATE --> BLDGS
    TERRAIN --> WATER
    EVENTS --> MODALS
    EVENTS --> ENV
    EVENTS --> AUDIO
    BUILD --> BLDGS
    BUILD --> TERRAIN
```

#### Recommended Godot Project Layout
```text
sumer-godot/
├── project.godot
├── assets/
│   ├── voxels/           # MagicaVoxel .vox sources & exported .glb meshes + palette.png
│   ├── shaders/          # euphrates_water.gdshader, salt_crust_terrain.gdshader, deluge_rain.gdshader
│   ├── audio/            # lyre_themes/, sfx_clay/, ambience_river_storm/
│   └── ui/               # Concept illustrations, patron deity portraits, cuneiform icons
├── data/                 # Data-driven Godot Resources (.tres) or JSON tables
│   ├── deities.json
│   ├── buildings.json
│   ├── decrees.json
│   ├── techs.json
│   ├── units.json
│   └── petitions/        # Authored branching narrative events per Act
├── scenes/
│   ├── main_menu.tscn
│   ├── world_basin.tscn
│   ├── buildings/        # ziggurat.tscn, barley_terrace.tscn, kiln.tscn, quay.tscn, ...
│   └── ui/               # hud.tscn, petition_modal.tscn, expedition_map.tscn, stele_replay.tscn
└── scripts/
    ├── autoload/         # sim_clock.gd, campaign_state.gd, narrative_director.gd, save_manager.gd
    ├── sim/              # hydrology_grid.gd, economy_sim.gd, combat_resolver.gd
    └── world/            # iso_camera.gd, building_placer.gd, citizen_visuals.gd
```

### 2.2 Decoupled Simulation Loop & Grid Hydrology

- **Fixed-Step Simulation (`SimClock`):** Simulation logic runs strictly inside deterministic ticks (e.g., `4 ticks/sec` at `1×` speed; `1 in-game Year = ~4–6 minutes` at `1×`, so a full 40-year campaign runs ~3–4 hours with pausing and `2×`/`4×` fast-forwarding!). Rendering and camera movement remain completely smooth at 60–120 FPS even while paused.
- **2D Cellular Hydrology & Salinity Grid (`64 × 64` Voxel Tiles):**
  - Each tile stores `elevation (0..5)`, `is_river`, `has_canal`, `sluice_open`, `water_flow (0..100)`, `salinity (0.0..1.0)`, `farming_mode`, and `building_ref`.
  - Whenever a canal is dug, a sluice toggled, or seasonal drought/flood hits, a fast BFS propagation pass recalculates `water_flow` downstream from river source tiles in `< 0.5 ms`!
  - Terrain shader reads a dynamic `64 × 64` `ImageTexture` (`R = moisture/flow`, `G = salinity`, `B = flood_depth`) so players **visibly watch green barley turn chalk-white with alkaline salt** and watch dry ochre riverbanks darken with moisture the instant a canal opens!
- **Living Micro-Citizens (`MultiMeshInstance3D`):** Labor allocation is crisp and deterministic at the district level (no frustrating pathfinding softlocks), while `MultiMeshInstance3D` renders 100–400 charming voxel villagers carrying barley baskets, paddling reed barges, and marching in bronze phalanxes between real buildings!

### 2.3 3D Voxel Asset & Shader Pipeline

- **Authoring Workflow (`MagicaVoxel → .glb`):**
  - Sculpt buildings, stepped Ziggurat tiers (modular levels 1–7 stacked seamlessly!), mudbrick houses, palms, river barges, phalanx squads, and Kunga battle-carts in **MagicaVoxel** using a single locked 32-color **Mesopotamia Palette**.
  - Export clean optimized `.glb` meshes with baked per-vertex ambient occlusion (or Godot SDFGI/SSAO) for crisp voxel bevels and tiny GPU memory footprint.
- **Signature Godot 4 Shaders:**
  - **`euphrates_water.gdshader`:** Animated stepped-voxel water ripples, depth-based color gradient (shallow silt-teal → deep lapis-turquoise), shoreline white foam where water meets mudbrick quays, and a uniform `deluge_water_y` driven smoothly during Act IV!
  - **`salt_crust_terrain.gdshader`:** Blends lush irrigated green, sun-baked ochre, damp riverbank silt, and sparkling pale **alkaline salt-crust** per tile directly from the live `hydrology_grid` texture.
  - **`brazier_glow.gdshader` + `OmniLight3D`:** Flickering warm golden torches atop the Ziggurat and Lapis Gate that cast dramatic night/storm shadows during droughts, sieges, and the Great Deluge.

### 2.4 Save System & Data-Driven Content

- **Full Pause-and-Save:** Quick-save (`F5`), autosave at each Season/Act milestone, and multiple save slots stored in `user://saves/*.json` capturing the exact grid state, buildings, citizen counts, decrees, active petitions, rival relations, and seeded RNG state.
- **Zero-Code Narrative Authoring:** All **Court Petitions**, **Royal Decrees**, **Patron Deities**, and **Expedition Encounters** live in clean JSON / Godot `Resource` files so writing and balancing dozens of branching Sumerian stories requires zero GDScript rewrites.

---

## 3. Gameplay Specification

### 3.1 Core Loop & Real-Time-With-Pause Pacing

#### Moment-to-Moment Loop (Minutes)
1. **Pause & Plan:** Survey your 3D river bend—check which terraces are turning pale with salt, where to dig the next canal branch, and how to split your citizen workforce across Farms, Kilns, Foundries, and Quays.
2. **Build & Engineer:** Place voxel buildings on elevation-tiered mounds, toggle farming plots between *Intensive*, *Balanced*, and *Fallow Flush*, and dispatch Dilmun/Elam trade barges for Copper and Tin.
3. **Judge & Decree:** Pause as your **Sukkal** (NPC Royal Vizier) presents an illustrated **Court Petition** or rival city-state envoy. Enact a **Royal Decree** (`Me` Law) to steer your city through crisis.
4. **Defend & Expand Reach:** Rally Bronze Phalanxes and Kunga Battle-Carts against rival raids or launch narrative expeditions to Humbaba's Cedar Forest and Sacred `Me` shrines.

#### Campaign Victory & Defeat Conditions (40 In-Game Years)
- **Victory 1 — *Nam-Lugal* (The Great Ziggurat):** Complete all **7 Tiers of Etemenanki** (requiring Sacred Cedar, Bitumen, Bronze, Silver, and high Devotion) atop high ground (`Elevation >= 3`) before the Deluge peaks on Year 40, sheltering your citizens above the storm.
- **Victory 2 — *Ziusudra's Ark* (The Great Barge):** Research *Ark Hull Waterproofing*, construct the monumental **Great Barge** at your River Quay, stockpile Barley & Bitumen, and embark with your surviving citizens and **5+ Sacred `Me` Tablets** as the waters swallow the valley.
- **Defeat Conditions:** **Unrest hits 100%** for 15 consecutive days (your citizens depose you into the desert), **Population falls to 0** (famine/siege collapse), or **the Great Deluge submerges your unfinished Ziggurat/Ark** on Year 40.
- **Permanent Legacy (*Sumerian King List*):** Every finished campaign—victory or glorious ruin—is engraved onto your local **Sumerian King List** archive with a generated Stele Summary, unlocking new Patron Deity challenges, starting river maps, and Hard/Mythic difficulty modifiers.

---

### 3.2 Civic Tension: Devotion & Unrest + Royal Decrees

Adapted from *Frostpunk*'s emotional heartbeat for Bronze Age Mesopotamia, two civic meters govern your city's soul:

- **Devotion (`0–100`):** Your people's faith in your Patron Deity and your divine right to rule (*Nam-Lugal*). Raised by building Ziggurat tiers, hosting Barley-Beer Festivals, honoring Clay Contracts, and ruling justly in Court Petitions. High Devotion (`>= 75`) grants `+15%` construction speed and unlocks Patron Miracles.
- **Unrest (`0–100`):** Anger driven by Barley shortages, brutal Corvée shifts, salt-ruined farms, unanswered raids, or unpopular decrees. At `>= 75`, workshops strike; at `100`, an ultimatum timer begins—restore order or be overthrown!

#### The Book of Royal Decrees (`Me` Laws — Permanent Moral Forks)
Every 2–3 in-game years, you may carve one irreversible **Royal Decree** into wet clay. Each choice grants immediate survival power at a lasting social or ecological cost:

| Decree Dilemma | Option A (Pragmatic / Harsh) | Option B (Humane / Pious) |
| :--- | :--- | :--- |
| **Labor Mandate** | **Corvée Shift Law:** `+25%` construction & kiln output; `+12` permanent Unrest & occasional injuries. | **Temple Guild Wages:** Pay extra Barley rations for `+10` Devotion & `+15%` bronze/craft quality. |
| **Water Crisis** | **Upstream Sluice Seizure:** `+25` local river flow immediately; downstream rival cities turn hostile & raid. | **Sacred Water Sharing:** `-10` local flow during drought, but rivals offer Silver/Copper tribute & NAPs. |
| **Salinity Policy** | **Double-Crop Extraction:** Ignore salt warnings for `+35%` Barley today; accelerates salinization `1.5×`. | **Enki's Fallow Ordinance:** Mandates 1-in-3 plots fallow; lowers short-term output but halves long-term salt. |
| **Deluge Preparation** | **Ark of the Chosen:** Restrict Great Barge space to artisans & elites (cheaper Ark, huge Unrest spike). | **Barge of All Reeds:** Expand Ark hull for every citizen (`+60%` Cedar/Bitumen cost, soaring Devotion). |

---

### 3.3 Economy, Workforce & Soil Salinization

#### Six Core Resources + Population Workforce

| Resource | Sumerian Term | Source | Primary Sinks | Strategic Role |
| :--- | :--- | :--- | :--- | :--- |
| **Barley** | *She* | Irrigated Terraces | Citizen rations, Army upkeep, Beer Festivals | Daily survival staple; choked by Soil Salinization. |
| **Mudbrick** | *Im* | Clay Pits & Brick Kilns | Houses, Ramparts, Ziggurat core, Canals | Primary city-building backbone. |
| **Reeds & Bitumen** | *Gi / Esir* | Marsh Yards & Bitumen Seeps | Canal waterproofing, Barges, Siege shields, Ark hull | Hydraulic maintenance and flood survival. |
| **Bronze** *(Cu + Sn)* | *Zabar* | **Smelted** at Foundry from imported Copper (Dilmun) + Tin (Elam) | Phalanx infantry, Kunga Battle-Carts, elite tools | Forces active maritime/caravan trade management. |
| **Silver** | *Ku-babbar* | River Quay tolls, Bazaars, Tribute, Expeditions | Buying Copper/Tin/Cedar, diplomacy bribes, Hero wages | Liquid trade currency. |
| **Sacred Cedar** | *Eren* | Northern Cedar Expeditions & High-Risk Rafts | Upper Ziggurat tiers (4–7), Great Barge (Ark), Royal Palace | Act III–IV strategic bottleneck. |

#### Hydraulic Flow & Soil Salinization Formula (Per Farm Tile)
Every irrigated agricultural tile computes live output from its connected **Canal Flow (`F`, 0–100)** and **Soil Salinity (`S`, 0.0–1.0)**:

$$\text{Barley/day} = \text{BaseYield}(\text{Level}) \times \left(0.4 + 0.6 \times \frac{F}{100}\right) \times \left(1 - 0.65 \times S^{1.5}\right)$$

- **Farming Modes (Toggleable Per Terrace):**
  - *Intensive:* `1.30×` Barley yield, `+0.025` Salinity/year.
  - *Balanced:* `1.00×` Barley yield, `+0.010` Salinity/year (reduced to `~0` with adjacent Drainage Canals).
  - *Fallow Flush:* `0×` Barley yield, `-0.080` Salinity/year (flushes white salt-crust back to lush green!).
- **Visual Feedback in 3D:** You never have to hunt through a spreadsheet to spot a salinity crisis—your lush emerald voxel barley fields literally bleach into cracked alkaline white before your eyes!

---

### 3.4 City Districts, Buildings & Edubba Tech Tree

#### Twelve 3D Voxel City Buildings

| Building | Sumerian Name | Function & 3D Voxel Role |
| :--- | :--- | :--- |
| **Great Ziggurat** | *E-temen* | City heart & Act IV Wonder; physically grows 1 → 7 stepped tiers with lapis sanctuary & blazing braziers. |
| **Canal & Sluice Gate** | *Pa-gal* | Carved water tiles carrying Euphrates flow inland; Sluice Gates raise/lower to regulate flow & drainage. |
| **Irrigated Barley Terrace** | *A-sha* | Must border water/canal; shifts visually between lush green, golden harvest, blue fallow-flush, and white salt-crust. |
| **Mudbrick Courtyard House** | *E-gal* | Houses citizens (workforce cap); upgrades from reed huts → sun-baked brick → rooftop palm courtyards. |
| **Brick Kiln & Clay Pit** | *Udun-im* | Produces Mudbrick with animated rising pixel-voxel smoke plumes. |
| **Bitumen Seep & Reed Yard** | *Esir-gi* | Placed on marsh/lowland tiles; harvests waterproofing Bitumen & Reeds (vulnerable first in Act IV Deluge!). |
| **Bronze Foundry** | *E-simug* | Glowing amber furnace smelting Copper + Tin into Bronze. |
| **River Quay** | *Kar* | Built along main Euphrates bank; collects Silver tolls, launches Dilmun/Elam trade barges, and builds the Great Ark. |
| **Edubba (Tablet House)** | *E-dub-ba* | Lapis-trimmed scribe school generating Cuneiform Insight to unlock technologies. |
| **Mudbrick Rampart & Lapis Gate** | *Bad-gal* | Modular voxel perimeter walls & blue glazed gate towers protecting against raids. |
| **Temple Infirmary** | *Asutu* | Heals wounded soldiers (*Enki's Mercy*) and injured Corvée workers. |
| **Brewery & Festival Plaza** | *E-kash* | Converts surplus Barley into Sumerian beer & festivals to boost Devotion and quell Unrest. |

#### Edubba Cuneiform Tech Tree (4 Schools × 4 Tiers)
1. **Hydraulics (School of Enki):** *Shaduf Water Lifts* → *Baked-Brick Levees* → *Deep Drainage Channels* → *Ark Hull Waterproofing*.
2. **Metallurgy & War (School of Ningirsu):** *Copper Spearheads* → *Close-Order Phalanx Drill* → *Tin-Bronze Alloying* → *Kunga Hybrid Breeding*.
3. **Statecraft & Trade (School of Utu):** *Standardized Shekel Weights* → *Granary Ledgers* → *Dilmun Navigation Charts* → *Clay Contract Law*.
4. **Astral Divination (School of Nanna/Inanna):** *Star-Chart Weather Omens* (forecasts droughts & flood surges 1 year early!) → *Temple Medicine* → *Votive Battle Steles* → *Mastery of the Me*.

---

### 3.5 Military Defense, Expeditions & Combat Rules

#### Seven Historical-Mythic Units
1. **Reed-Shield Levy (`Erin`):** Fast, cheap militia; strong in marshes, weak to phalanx.
2. **Phalanx Spearman (`Shukergallum`):** Heavy bronze shield-wall; blunts Battle-Carts head-on, anchor of city defense.
3. **Slinger & Composite Archer (`Pan-gal`):** Phase 1 volley specialists; shreds slow infantry from ramparts.
4. **Kunga Battle-Cart (`Gish-gigir`):** 4-wheeled solid-wood heavy chariot pulled by donkey-onager hybrids; shatters open-plain flanks, bogged in marshes.
5. **River War-Barge (`Magur`):** High-speed Euphrates assault & escort craft; protects Dilmun trade lanes & contests *Inanna's Boat of Heaven*.
6. **Sapper & Siege Ram (`Gish-gid`):** Breaches rival walls on regional expeditions.
7. **Sacred Temple Retinue (`Lugal-kur`):** Patron-blessed elite guard; vital against mythic bosses (Humbaba, Anzu).

#### Deterministic 4-Phase Combat & Stele Battle Chronicle
Whether defending your city's Lapis Gate against an Elamite raid or resolving a regional expedition, battles resolve cleanly through **4 Phases** (and replay as an illustrated horizontal **Sumerian Relief Stele** echoing the *Stele of the Vultures*):
1. **Skirmish & Volley** (Archers & Rampart towers)
2. **Kunga Battle-Cart Shock** (Penalized `-40%` in marshes; blunted if defender Phalanx `>= 35%`)
3. **Phalanx Clash & Siege** (Counter matrix `1.35×` / `0.75×`, Rampart damage)
4. **Resolution & Enki's Mercy** (Monotonic Lanchester-blended casualty curve: $\text{Loss}_{\text{loser}} = \min(0.85,\; 0.30 + 0.55(1 - R^{-0.85}))$, $\text{Loss}_{\text{winner}} = 0.30 R^{-1.35}$; `40%–60%` of your fallen return wounded to your **Temple Infirmary** instead of dying permanently!)

---

### 3.6 Rival City-States & Clay Contract Diplomacy

On the **Regional Mesopotamia Overlay Map**, 7 classic Sumerian neighbors (Kish, Nippur, Lagash, Umma, Uruk, Ur, Eridu) live and react dynamically to your actions:
- **Upstream & Downstream Water Politics:** Raising your diversion sluices during a drought saves your Barley—at the cost of angering downstream Ur or Eridu into cutting off Dilmun copper access or launching river raids!
- **Binding Clay Contracts:** Negotiate *Water-Sharing Accords*, *Non-Aggression Pacts*, *Dilmun Trade Charters*, or *Tribute* with rival Ensi. Breaking an active contract early triggers **Utu's Disfavor** (`-20%` trade return + diplomatic hostility).
- **Nippur's Ekur Sanctuary:** Sending Silver offerings or defending Nippur earns *Divine Legitimacy* and Sacred `Me` tablets crucial for the Act IV ending.

---

## 4. Storytelling, World Building & Map Design

### 4.1 Opening Sequence & Patron Deities

Each campaign opens with a short, atmospheric in-engine 3D camera sweep over the misty golden dawn of the Euphrates as your **Sukkal** (NPC Vizier) unrolls a wet clay prism:

> *"When the kingship descended from heaven, the marsh waters parted. Between the Two Rivers rose a mound of sun-baked silt. Stamp your seal, Ensi—for the waters remember who built, and who washed away."*

Choosing one of **6 Patron Deities** shapes both your strategic build and your narrative lens (unique deity-flavored Court Petitions and Ziggurat shrine motifs):
- **Enki (Lord of the Abzu — Eridu):** `-25%` Soil Salinization rate, `-20%` Canal & Barge costs, starts with *Shaduf Lifts*.
- **Inanna (Queen of Heaven & War — Uruk):** `+15%` Hero & Sacred Retinue power, bonus expedition rewards, unique *Me* heist events.
- **Enlil (Lord of Wind & Command — Nippur):** `-15%` Ziggurat tier costs, `+15%` Rampart defense, bonus Devotion from monuments.
- **Utu (Sun Judge of Trade — Sippar):** `+20%` Dilmun & Elam trade yields, stronger Clay Contracts, reduced Unrest from taxes.
- **Nanna (Moon Shepherd — Ur):** `+10%` Temple Infirmary recovery, early 1-year weather/flood omens, bonus night-raid defense.
- **Ningirsu (Thunder Plough & Spear — Lagash):** `+12%` Phalanx defense, faster canal digging, bonus spoils from Elamite raids.

### 4.2 Dual-Layer Narrative Architecture

1. **Authored 4-Act Mythic Arc & Branching Court Petitions:**
   - Handcrafted story arcs delivered by your **Sukkal**, temple priests, canal engineers, Dilmun sailors, and foreign envoys.
   - Choices set persistent story flags (e.g., *sparing a desperate Umma refugee barge* in Act II leads those refugees to warn you of an Elamite flank attack—or bring extra hands to seal your Ark hull—in Act IV!).
2. **Emergent Living Chronicle & End-of-Run Stele:**
   - Every law carved, drought survived, battle won, and oath broken is compiled into a browsable **Clay Chronicle**—culminating in a unique multi-panel **Sumerian King List Ending** summarizing what kind of ruler you became (*"The Merciful Canal-Builder"*, *"The Iron Tyrant of the Dry Plain"*, *"Savior of the Reeds"*).

### 4.3 Local 3D Basin Map & Regional Expedition Map

- **Primary View — Local 3D Voxel City Basin (`64 × 64` Tiles, Elevations `0–5`):**
  - Sculpted around a dramatic bend of the **Euphrates** flowing NW → SE.
  - **Lowland Marshes (`Elevation 0–1`):** Lush reeds, rich bitumen seeps, easiest irrigation—**first to drown during the Act IV Great Deluge!**
  - **Alluvial Terraces (`Elevation 2`):** Prime barley plains crisscrossed by player-dug canals; vulnerable to creeping salinization and late-Act IV floodwaters.
  - **High Mudbrick Mounds & Escarpments (`Elevation 3–5`):** Harder to irrigate early (requires Shaduf Lifts / higher sluices), but **stays dry through the peak of the Deluge**—ideal bedrock for your Great Ziggurat!
  - Multiple selectable starting river maps (*The Bend of Uruk*, *The Marshes of Eridu*, *The Twin Forks of Kish*) for high replayability.
- **Secondary View — Regional Mesopotamia Expedition Map:**
  - Crisp illustrated Bronze Age basin map linking your city to **Dilmun** (Gulf Copper), **Elam** (Zagros Tin), **Humbaba's Cedar Forest** (Northern Timber), **Nippur's Ekur**, and rival city-states for sending barges, diplomats, and hero expeditions.

```mermaid
flowchart LR
    CEDAR["Northern Cedar Frontier\n(Humbaba Boss • Sacred Cedar)"] -->|Timber Rafts| CITY
    ELAM["Zagros Foothills & Elam\n(Tin Caravans • Mountain Raiders)"] <-->|Overland Trade / Raids| CITY
    CITY["YOUR 3D VOXEL CITY-STATE\n(Elevations 0..5 • Canals • Ziggurat • Ark)"]
    CITY <-->|Euphrates River Barges| NIPPUR["Sacred Heartland: Nippur & Rivals\n(Ekur Sanctuary • Clay Contracts • Gu-Edin)"]
    CITY <-->|Southern Marsh Delta| DILMUN["Persian Gulf: Dilmun Gate\n(Copper Imports • Deluge Surge Origin)"]
    DILMUN -.->|Act IV Rising Floodwaters| CITY
```

### 4.4 Four-Act Campaign & Major World Events

| Act & Years | Major Events & Environmental Shifts | Strategic & Narrative Tension |
| :--- | :--- | :--- |
| **Act I: Dawn of the Reeds** *(Years 1–8)* | **The Receding Silt** · **First Dilmun Sail** · **Envoy of Nippur** | Establish stable Barley & Mudbrick loops, dig initial canals, house growing refugees, choose first Royal Decrees. |
| **Act II: Bronze & Rivalry** *(Years 9–20)* | **Inanna's Boat of Heaven** *(escort/intercept golden Me barge)* · **The Gu-Edin Drought** *(30% river drop for 2 years)* · **Humbaba's Cedar Expedition** | Forge Bronze from Dilmun Copper + Elam Tin, navigate upstream/downstream water diplomacy, send Hero expeditions north for Cedar. |
| **Act III: Salt & Wrath** *(Years 21–32)* | **The White Harvest** *(accelerated salinization)* · **The Anzu Storm** *(lion-headed storm bird disrupts astral omens until hunted)* · **Elamite & Gutian Incursion** | Rotate fallow fields & dig deep drainage while defending your ramparts against mountain hordes; stockpile Cedar & Bitumen for the finale. |
| **Act IV: The Seven-Day Deluge** *(Years 33–40)* | **Enki's Whisper Through the Reed Wall** *(Year 33 warning)* · **The Rising Waters** *(Years 35–40: 3D water plane rises across Elevation 0 → 1 → 2 under dark storm skies!)* | Evacuate lowland districts to high ground, keep Devotion from collapsing, and finish the **Tier-7 Great Ziggurat** or launch **Ziusudra's Great Barge** before the valley disappears! |

---

## 5. Theme, 3D Voxel Art Direction & Audio

### 5.1 Real-Time 3D Voxel Aesthetic & Lighting

*Sumer* commits fully to a **Real-Time 3D Voxel Diorama** in Godot 4 (`Forward+`)—combining chunky, handcrafted MagicaVoxel silhouettes with rich modern lighting:
- **Camera:** Tactile orthographic/low-FOV (`25°–32°`) 3D isometric rig with smooth **360° orbit rotation**, zoom-in to watch miniature voxel citizens and blazing Ziggurat braziers, and zoom-out to survey your entire canal network.
- **Dynamic Sun & Weather Cycle:** Warm golden-hour sunlight with long diagonal architectural shadows in Act I–II → dusty amber haze during the Gu-Edin Drought → brooding storm-lapis sky with flashing lightning, diagonal rain particles, and glowing orange city braziers during the Act IV Deluge!

![Sumerian City-State 3D Voxel Diorama Concept](assets/concept-city-diorama.png)

### 5.2 Color Palette & Tactile UI/UX

#### Authentic Mesopotamian Palette ("Sun-Baked Clay, Lapis & Gold")

| Swatch Name | Hex Code | Usage |
| :--- | :--- | :--- |
| **Sun-Baked Mudbrick** | `#C89258` / `#9A6338` | Ziggurat terraces, houses, ramparts, sunlit voxel geometry. |
| **Sacred Lapis Lazuli** | `#1D3E8A` / `#3B6FD4` | Glazed sanctuary gates, temple roofs, Royal Decree wax/clay accents. |
| **Euphrates Silt-Teal** | `#2E6F73` / `#4FA3A5` | 3D river shader, irrigation canals, rising Deluge floodwaters. |
| **Irrigated Barley-Green** | `#6E8F3D` / `#A8B84E` | Fertile terraces, date palm groves, marsh reeds. |
| **Alkaline Salt-Crust** | `#E8DFCE` | Dynamic terrain shader overlay visibly bleaching over-farmed soil. |
| **Burnished Bronze & Gold** | `#D9A441` | Braziers, phalanx shields, victory crowns, active UI controls. |
| **Bitumen Obsidian** | `#161310` / `#1F1B17` | Carved basalt HUD framing, night shadows, waterproof Ark hulls. |

#### UI/UX Philosophy
- **Diegetic, Minimal HUD:** Thin carved-basalt top bar (Resources, Workforce, Devotion/Unrest, Year/Act, Speed `|| 1× 2× 4×`) leaving **85%+ of the screen** open to your living 3D voxel diorama.
- **Zero Spreadsheet Friction:** Hovering any tile or building shows instant clear tooltips (Flow, Salinity, Production); toggling **Hydrology Lens (`H`)** or **Elevation Lens (`E`)** color-overlays the 3D terrain cleanly for canal & flood planning.
- **Typography:** Monumental serif display headings (*Cinzel*) paired with clean tabular sans (*Plus Jakarta Sans*) for crisp readability on desktop monitors.

![Two-Rivers Basin & Expedition Map Concept](assets/concept-world-map.png)

### 5.3 Character, Citizen & Mythic Roster

![Sumerian Characters, Units & Mythic Roster Concept](assets/concept-characters-sukkal.png)

| Character / Archetype | Visual Silhouette (3D Voxel + Portrait) | Role in Game & Story |
| :--- | :--- | :--- |
| **The Lugal / Ensi (You)** | Tufted fleece royal mantle (*kaunakes*), lapis crown, ceremonial mace. | Represented through your choices, Royal Decrees, and King List legacy. |
| **The Sukkal (NPC Royal Vizier)** | Hooded deep-lapis robe holding a reed stylus, cylinder seal, and clay tablet. | Your constant narrative advisor—brings Court Petitions, warns of salt/droughts, and chronicles your reign. |
| **Sumerian Citizens** | Tiny chunky voxel villagers in ochre tunics hauling barley sheaves, mudbricks, and water jars. | Animate your city dynamically based on workforce assignments and Unrest mood. |
| **Bronze Phalanx & Kunga Cart** | Conical copper helmets, tall riveted body shields, 4-wheel donkey-onager battle-carts. | Garrison your ramparts and march on expeditions. |
| **Dilmun Sea Merchant** | Wide reed sun-hat, bitumen-sealed sailing barge stacked with copper ingots. | Docks visually at your River Quay to deliver trade cargoes. |
| **Humbaba & Anzu (Mythic Threats)** | Towering cedar-bark giant (Humbaba) & colossal lapis-winged lion-headed eagle (Anzu). | Centerpiece narrative expedition bosses & Act III storm threat. |

### 5.4 Key Scenes & Atmospheric Progression

1. **Golden-Hour City Diorama (Act I–II):** Warm sunbeams raking across mudbrick courtyards, swaying voxel date palms, shimmering turquoise canals, and bustling reed barges docking at your Quay.
2. **The Bleaching Plain (Act II–III):** Harsh dry ochre haze during drought as pale alkaline salt-crust creeps visibly across neglected barley plots—rewarding players who engineered drainage and fallow rotations.
3. **Torchlit Court Petition & Book of Decrees:** Pausing the 3D city with a gentle depth-of-field blur as a crisp carved-clay narrative modal slides in, presenting illustrated portraits and high-stakes moral choices.
4. **The Stele Battle Chronicle:** Horizontal carved Mesopotamian relief frieze replaying 4-phase clashes with bronze impacts and *Enki's Mercy* casualty summaries.
5. **The Seven-Day Great Deluge (Act IV):** The centerpiece visual payoff—storm-lapis clouds roll over the basin, lightning illuminates your towering Ziggurat braziers, diagonal rain lashes the canals, and the 3D turquoise water plane **physically rises** across lowland terraces as citizens scramble uphill toward your Ziggurat or Great Barge!

### 5.5 Audio & Soundscape Direction

- **Adaptive Sumerian Score:** Sparse, atmospheric acoustic palette centered on the **Bull-Headed Lyre of Ur**, clay frame drums, and reed flute—calm and warm in Act I, tense rhythmic percussion during raids/droughts, deep resonant storm drones and choral horns during the Great Deluge.
- **Tactile Diegetic SFX:** Wet clay stamp *thud* when enacting a Royal Decree, trowel-and-brick placement clicks, rushing sluice water when opening canals, bronze anvil clangs at the Foundry, and thunder cracks as floodwaters climb.

---

## 6. Godot 4 Implementation Roadmap

This phased roadmap is structured so you can spin up a fresh Godot 4 project immediately and reach a gorgeous, playable vertical slice fast:

| Phase | Milestone Goal | Concrete Deliverables |
| :--- | :--- | :--- |
| **Phase 0: Godot 4 Project & Voxel River Scene** *(Week 1)* | Prove the visual look immediately! | Godot 4 `Forward+` project, 360° isometric camera rig, `64 × 64` tiered elevation terrain (`0–5`), golden-hour directional lighting + soft shadows, `euphrates_water.gdshader` with rising flood uniform, and first MagicaVoxel `.glb` test Ziggurat. |
| **Phase 1: Canal Hydrology & City Building** *(Weeks 2–3)* | Tactile city-builder core | Interactive tile placement for all 12 voxel buildings, Canal digging & Sluice toggling, real-time BFS `water_flow` + `salinity` grid feeding `salt_crust_terrain.gdshader`, `SimClock` (Pause/1×/2×/4×), and modular Ziggurat tier stacking (1 → 7). |
| **Phase 2: Economy, Citizens & Royal Decrees** *(Weeks 4–5)* | *Frostpunk*-grade strategic tension | Barley/Mudbrick/Bitumen/Copper+Tin→Bronze/Silver/Cedar economy, workforce allocation, **Devotion & Unrest** meters, **Book of Royal Decrees**, Edubba 4-school tech tree, and animated `MultiMeshInstance3D` voxel haulers & barges. |
| **Phase 3: Storytelling, Petitions & Expeditions** *(Weeks 6–8)* | Narrative & regional campaign heart | `NarrativeDirector` + 30+ data-driven Court Petitions with persistent story flags, 6 Patron Deities, Regional Mesopotamia Expedition Map, Dilmun/Elam trade, Clay Contracts with rival city-states, 4-Phase Combat & Stele Battle Chronicle. |
| **Phase 4: The Great Deluge Finale & Polish** *(Weeks 9–10)* | Unforgettable complete 40-year run | Act IV storm lighting, rain particles, rising 3D Deluge floodwaters submerging lowland tiles, Great Ziggurat & Ziusudra's Ark victory cinematics, persistent *Sumerian King List* archive, adaptive lyre/storm audio, and save/load polish. |
