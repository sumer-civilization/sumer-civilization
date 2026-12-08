# SUMER: River of Decrees
## Game Design Document (GDD) — v1.1 (Locked Baseline)

> **Repository:** `sumer-civilization`  
> **Genre:** Persistent Seasonal Multiplayer Browser Strategy (4X-Lite / Hydraulic Empire Builder) with Native MCP AI Vizier Integration  
> **Setting:** Historical-Mythic Early Bronze Age Mesopotamia (c. 2900–2350 BCE)  
> **Visual Style:** Voxel-Sculpted, Pixel-Rendered Isometric 2.5D ("Sun-Baked Clay, Lapis & Gold")  
> **Platform:** Modern Web Browsers (Desktop & Mobile) + Remote MCP Server  

---

## Table of Contents

1. [Executive Vision & Core Pillars](#1-executive-vision--core-pillars)
2. [Lessons from `terminal.army` & Classic PBBGs](#2-lessons-from-terminalarmy--classic-pbbgs)
3. [The MCP "Sukkal" System & 7-Day Throne Tether](#3-the-mcp-sukkal-system--7-day-throne-tether)
4. [High-Level Technical Architecture](#4-high-level-technical-architecture)
5. [Gameplay Specification](#5-gameplay-specification)
   - [5.1 Core Loops & 42-Day Dynasty Season](#51-core-loops--42-day-dynasty-season)
   - [5.2 Economy, Trade & Soil Salinization](#52-economy-trade--soil-salinization)
   - [5.3 City Districts, Buildings & Cuneiform Tech Tree](#53-city-districts-buildings--cuneiform-tech-tree)
   - [5.4 Military Units & Deterministic Combat Rules](#54-military-units--deterministic-combat-rules)
   - [5.5 Offline Protection, Anti-Snowball & Catch-Up Systems](#55-offline-protection-anti-snowball--catch-up-systems)
   - [5.6 Diplomacy, Clay Contracts & City Leagues](#56-diplomacy-clay-contracts--city-leagues)
6. [Storytelling, World Building & Map Design](#6-storytelling-world-building--map-design)
   - [6.1 Opening Sequence & Patron Deities](#61-opening-sequence--patron-deities)
   - [6.2 Dual-Layer Story Architecture](#62-dual-layer-story-architecture)
   - [6.3 World Geography & Hydrological Map Topology](#63-world-geography--hydrological-map-topology)
   - [6.4 Major Seasonal & Dynamic World Events](#64-major-seasonal--dynamic-world-events)
7. [Theme & Art Direction](#7-theme--art-direction)
   - [7.1 Selected Art Pipeline: Voxel-Sculpted, Pixel-Rendered Isometric 2.5D](#71-selected-art-pipeline-voxel-sculpted-pixel-rendered-isometric-25d)
   - [7.2 Color Palette & UI/UX Aesthetic](#72-color-palette--uiux-aesthetic)
   - [7.3 Character & Mythic Roster](#73-character--mythic-roster)
   - [7.4 Key Scenes & Visual Composition](#74-key-scenes--visual-composition)
8. [Implementation Roadmap & Locked Decisions](#8-implementation-roadmap--locked-decisions)

---

## 1. Executive Vision & Core Pillars

### 1.1 Elevator Pitch
**SUMER: River of Decrees** is a persistent, browser-based multiplayer strategy game set in historical-mythic Bronze Age Mesopotamia. Hundreds of players rise from mudbrick reed villages along the Tigris and Euphrates into towering Ziggurat city-states over **42-day Dynasty Seasons**. You engineer irrigation canals, manage soil salinization, trade with Dilmun for bronze metals, march phalanxes and battle-carts, seize divine *Me* tablets, and race to survive the **Seven-Day Great Deluge**.

Inspired by the asynchronous charm and MCP agent hook of `terminal.army`—while solving the late-game burnout and bot-apathy of classic persistent strategy games—*Sumer* lets players connect their own AI agent as a **Royal Vizier (`Sukkal`)** with player-defined permissions, while enforcing a ruthless **7-day human presence tether ("The Silent Throne")**: if the human ruler fails to sit on the throne in the browser once a week, the Vizier's Cylinder Seal shatters and MCP access is severed.

### 1.2 Five Design Pillars

| Pillar | Definition | Player Experience |
| :--- | :--- | :--- |
| **1. Living Geography, Not a Spreadsheet** | Water flows downhill from Kish to Eridu; canals can be dug or dammed; soil salinizes if over-farmed; rivers act as 3× logistics highways. | Map position and engineering matter as much as troop counts. |
| **2. Finite, Dramatic Seasons (42 Days)** | Every server shard plays through 4 authored historical-mythic acts culminating in the Great Flood, then archives winners into the permanent *Sumerian King List*. | Clear beginning, escalating middle, unforgettable climax—zero eternal stagnation. |
| **3. Human-First AI Co-Play (MCP)** | Native remote MCP lets your AI agent serve as Scribe, Analyst, or Full Vizier (user-configured), **hard-tethered to a 7-day human browser check-in** and rewarded by human-present bonuses. | Eliminates tedious daily clicking without letting headless bot farms replace human drama. |
| **4. Respectful Persistence** | Personal 8-hour Night Watch shields, 40–60% wounded-troop recovery (*Enki's Mercy*), and underground vaults prevent single-night rage-quit wipeouts. | Tension and stakes stay high without requiring 3:00 AM alarm clocks. |
| **5. Tactile Clay & Lapis Craft** | Voxel-sculpted, pixel-rendered isometric dioramas paired with a blazing-fast keyboard command palette (`/` or `Ctrl+K`). | Cozy visual warmth of a living diorama with the speed and depth of a strategy veteran's tool. |

---

## 2. Lessons from `terminal.army` & Classic PBBGs

Persistent browser-based strategy games (PBBGs) like **OGame**, **Travian**, and **`terminal.army`** hook players powerfully in Week 1, then routinely suffer steep drop-offs in Weeks 2–4. Below is the structural diagnosis and *Sumer*'s explicit counter-design:

| Classic Failure Mode | Why Players Fall Off | *Sumer: River of Decrees* Solution |
| :--- | :--- | :--- |
| **1. Exponential Snowballing** | Higher resource mines compound forever; early leaders become mathematically untouchable by Day 14. | **Soil Salinization** penalizes hyper-concentrated single-city farming; **Elamite/Gutian Incursions** dynamically target top-hegemony alliances; late joiners receive *Fertile Silt* catch-up buffs. |
| **2. The 3:00 AM Fleetsave Trap** | Going offline means waking up zeroed—losing 3 weeks of progress in one overnight attack. | **Watch of Nanna (8-hour Night Watch)**: defender-chosen daily window grants +100% incoming siege travel time, +50% wall defense, and 75% loot shielding. Plus **40–60% wounded recovery** prevents total wipeouts. |
| **3. Chore Fatigue vs. Bot Apathy** | Without automation, managing 8+ settlements becomes a dull chore list. With unconstrained MCP/bots (as seen when agents get full unguarded loops), players stop logging in and lose emotional attachment. | **Granular MCP Permissions** (defaulting to *Royal Scribe*: intel + routine upkeep) remove chores, while the **7-Day Human Presence Cutoff**, **Lugal's Gaze** (+10% live-order morale), and interactive browser crises keep humans emotionally in the driver's seat. |
| **4. Featureless Coordinate Grids** | Space coordinates (`[1:234:8]`) lack terrain, chokepoints, or regional storytelling. | **Hydrological Two-Rivers Map**: upstream dams, marsh ambushes, Gu-Edin border plains, Nippur religious heartland, and Dilmun Gulf trade routes create real geopolitical terrain. |
| **5. Endless Ghost-Town Endgame** | Servers never end; top players farm inactive zombies until everyone quits. | **42-Day Seasonal Lifecycle**: Days 36–42 trigger the **Great Deluge**, physically flooding outer low-lying hexes and forcing a decisive Ziggurat or Great Barge climax. |
| **6. Hostile / Raw UX** | Pure text interfaces scare away visually driven strategy players, while bloated web UIs frustrate power users. | **Tactile Browser UX**: gorgeous interactive isometric diorama paired with a built-in `/` Command Palette for instant keyboard speed. |

---

## 3. The MCP "Sukkal" System & 7-Day Throne Tether

In ancient Sumer, every king (`Lugal`) and god relied on a **Sukkal** (Grand Vizier, such as Enki's vizier Isimud or Inanna's Ninshubur) and a **Dubsar** (Cuneiform Scribe) who held a carved **Cylinder Seal (`Kishib`)** authorizing them to stamp clay tablets in the ruler's name.

*Sumer* turns the **Model Context Protocol (MCP)** directly into this core fantasy—giving players total freedom to delegate as little or as much as they dare, bound by one unforgiving law.

### 3.1 Granular Permission Tiers (Player-Configurable Scopes)

When a player mints an MCP Cylinder Seal in the Throne Room, they choose a preset or toggle individual OAuth 2.1 scopes. **Tier 1 (`Royal Scribe`) is the default preset.**

| Tier Preset | Enabled MCP Scopes | Allowed Agent Capabilities | Intended Playstyle |
| :--- | :--- | :--- | :--- |
| **Tier 0: Oracle** *(Read-Only)* | `sumer:read` | Inspect city ledgers, map tiles, river flows, scout reports, market rates, battle odds, and subscribe to incoming raid alerts via SSE. | Pure human execution; AI acts as strategic advisor and external alarm system. |
| **Tier 1: Royal Scribe** *(Default)* | `sumer:read`, `sumer:econ:upkeep`, `sumer:trade:capped` | All Oracle reads **plus** routine chores: drain salinized fields, repair canals, queue approved farm/kiln upgrades, dispatch recurring Dilmun trade barges within player-set silver caps. | **Sweet spot:** AI eliminates tedious daily maintenance while the human commands wars, expansion, and diplomacy. |
| **Tier 2: War Minister** | Tier 1 + `sumer:build`, `sumer:military:defend`, `sumer:scout` | Build any city district, recruit troops up to cap, send scout canoes, execute defensive garrisons and counter-intercepts. | Heavy co-op delegation for busy workweeks. |
| **Tier 3: Sovereign Proxy** *(Full Access)* | All scopes including `sumer:military:attack`, `sumer:diplomacy`, `sumer:decrees` | **Full ruthless control:** launch offensive wars, sign/break Clay Contracts, invoke divine *Me* decrees, and spend treasury freely. | Full autonomous agent experimenters—subject to the 7-day cutoff and social visibility rules below. |

### 3.2 The Ruthless Law: The 7-Day Human Presence Tether ("The Silent Throne")

> *"A seal without a hand is only clay."* — Proverb of Nippur

To ensure *Sumer* never degrades into an unattended bot graveyard, **every MCP Cylinder Seal is cryptographically coupled to a server-enforced 168-hour (7-day) Human Presence Lease**:

1. **How the Lease Renews:** The human player must authenticate in the **browser client** and complete a brief, genuine human-presence act (**"Sitting on the Throne"** — inspecting the live Throne Room and stamping an interactive visual Clay Seal / answering a live narrative court petition; takes ~10 seconds). Direct API and MCP calls **cannot** renew this lease.
2. **Countdown & Warnings:**
   - **120h elapsed (48h left):** Warning banner in MCP resource `sumer://throne/lease` and SSE notification `throne.lease.warning`.
   - **144h elapsed (24h left):** High-priority alert via MCP SSE + optional webhook (Discord/Email).
   - **162h elapsed (6h left):** Final omen warning (*"The Vizier's shadow lengthens over an empty throne"*).
3. **Hard Cutoff at 168h (7 Days Exact):**
   - The server immediately marks the lease `EXPIRED_SILENT_THRONE`.
   - **100% of MCP calls (both `tools/call` and `resources/read`) return HTTP `403 Forbidden` with structured MCP error `THRONE_SILENT_LEASE_EXPIRED`.**
   - Active automated agent rules halt cleanly; the city continues existing under normal offline rules (vulnerable after Night Watch expires, just like any absent ruler).
   - Re-entering the browser and Sitting on the Throne instantly restores the Cylinder Seal with a fresh 168-hour lease.

```mermaid
stateDiagram-v2
    [*] --> ActiveLease: Human authenticates in Browser\n& Stamps Throne Seal (T = 0h)
    ActiveLease --> Warning48h: T = 120h (No Browser Check-in)
    Warning48h --> ActiveLease: Human Browser Check-in
    Warning48h --> FinalWarning6h: T = 162h
    FinalWarning6h --> ActiveLease: Human Browser Check-in
    FinalWarning6h --> SilentThrone: T = 168h (7 Days Reached)
    SilentThrone --> SilentThrone: Any MCP Call -> 403 THRONE_SILENT_LEASE_EXPIRED
    SilentThrone --> ActiveLease: Human Logs into Browser\n& Reclaims Throne Seal
```

### 3.3 Why Humans Still Want to Play Personally (Anti-Hollowing Mechanics)

Even for players who unlock **Tier 3 (Full Access)**, *Sumer* intentionally makes human play **more fun and subtly stronger** than pure autopilot:
- **The Lugal's Gaze (+10% Morale):** Armies whose march or formation order was issued directly by a human in the browser within the last 12 hours gain `+10% Combat Morale` (capped, meaningful in close battles, not insurmountable).
- **Rate-Limit Parity:** MCP write tools share a realistic **Scribe Ink Quota** (e.g., max 20 write tool calls/hour, burst 5) so an agent cannot perform inhuman 10-actions-per-second micro-sniping.
- **Court Petitions & Interactive Omens:** Twice a week, visual narrative dilemmas appear in the Throne Room (e.g., *a rogue floodgate engineer*, *a wandering Gilgamesh bard*, *a secret Elamite envoy*) that award unique relics/buffs and are best resolved interactively in the browser.
- **Diplomatic Transparency ("Shadow of the Vizier"):** If >80% of a city-state's commands over the last 72 hours originated via MCP, rival spies inspecting that city see the subtle flavor tag *"Ruled by the Sukkal"*. This creates emergent meta-diplomacy without punishing AI users.
- **Full Scribe Audit Ledger:** Every single MCP tool call is logged in a readable in-game Cuneiform Ledger with undo/revoke buttons, letting players inspect *why* their agent made a trade or moved a barge.

---

## 4. High-Level Technical Architecture

The architecture is tailored for a lean, high-concurrency **Go backend** (matching the repository's Go workspace heritage), **PostgreSQL + Redis**, a **PixiJS v8** browser client, and a spec-compliant **Streamable HTTP MCP Gateway**.

### 4.1 System Topology

```mermaid
flowchart TB
    subgraph Clients["Player & Agent Surfaces"]
        WEB["Browser Client\n(TypeScript + React HUD + PixiJS v8)"]
        AGENT["External AI Agent\n(Claude / Cursor / Custom LLM)"]
    end

    subgraph Edge["Gateway & Auth Layer (Go)"]
        WS["API & WebSocket Gateway\n(REST + Live Push)"]
        MCP["MCP Gateway Server\n(Streamable HTTP POST + SSE\nOAuth 2.1 + 7-Day Lease Guard)"]
    end

    subgraph Core["Simulation & Game Services (Go)"]
        ACTOR["City & Region Actor Router\n(Single-Threaded per Shard/City)"]
        LAZY["Lazy Resource Evaluator\n(Exact Delta Math)"]
        SCHED["Event Queue Worker\n(Builds, Marches, Barges, Floods)"]
        COMBAT["Deterministic Combat Engine\n(Pure Function + Seeded PRNG)"]
        STORY["World Event & Chronicle Engine\n(42-Day Act Orchestrator)"]
    end

    subgraph Data["State & Persistence"]
        PG[("PostgreSQL 16\nACID State, Contracts,\nSeason Archives, Audit Ledger")]
        REDIS[("Redis 7\nZSET Event Timers, Pub/Sub,\nPresence Leases, Rate Limits")]
    end

    WEB <-->|HTTPS / WSS| WS
    AGENT <-->|MCP Streamable HTTP + OAuth 2.1| MCP

    WS --> ACTOR
    MCP -->|Scope + Lease + Rate-Limit Check| ACTOR

    ACTOR --> LAZY
    ACTOR --> SCHED
    SCHED --> COMBAT
    STORY --> SCHED

    ACTOR <--> PG
    ACTOR <--> REDIS
    SCHED <--> REDIS
    SCHED <--> PG
    COMBAT --> PG
    REDIS -->|Pub/Sub Push| WS
    REDIS -->|SSE Alerts| MCP
```

### 4.2 Simulation Model: Zero-Waste Lazy Evaluation + Deterministic Events

Running a per-second loop across 1,000+ cities wastes CPU and causes drift. Instead, *Sumer* uses a proven hybrid architecture:

1. **Lazy Evaluation for Continuous Economy:**
   - Each city stores `last_computed_at`, current resource balances, net production rates, water flow rate, and soil salinity slope.
   - Whenever *any* read, action, or incoming event touches a city, `EvaluateCity(city, targetTimestamp)` computes exact deltas via closed-form integrals (accounting for granary caps and salinity decay curves) and updates `last_computed_at`.
   - The browser smoothly interpolates counters locally at 60 FPS using the server-provided rate equations—zero polling required.
2. **Redis ZSET Deterministic Event Queue:**
   - Every finite timed event (`BUILD_COMPLETE`, `ARMY_ARRIVE`, `BARGE_TRADE`, `CANAL_SLUICE_SHIFT`, `FLOOD_SURGE`) is persisted in PostgreSQL (`scheduled_events` table for crash recovery) and indexed in a Redis Sorted Set keyed by exact millisecond Unix timestamp `exec_at`.
   - Go worker pools atomically claim due events, bring involved cities up to exact `exec_at` via lazy evaluation, resolve mutations inside an ACID PostgreSQL transaction (`SELECT ... FOR UPDATE` ordered by `city_id` ascending to prevent deadlocks), and publish deltas over Redis Pub/Sub to WebSockets and MCP SSE streams.
3. **Deterministic Combat Resolution:**
   - Combat is a pure Go package: `ResolveBattle(attacker, defender, tile, modifiers, seed) -> BattleReport`.
   - `seed = SHA256(season_id || event_id || exec_at_ms)`. Any battle can be deterministically replayed into the animated Stele Chronicle UI or verified for anti-cheat audits.

#### Event & Concurrency Sequence Flow

```mermaid
sequenceDiagram
    participant Redis as Redis ZSET Queue
    participant Worker as Go Event Worker
    participant PG as PostgreSQL (ACID)
    participant Combat as Deterministic Combat Engine
    participant Push as WebSocket / MCP SSE

    Redis->>Worker: Claim due event (ARMY_ARRIVE @ T)
    Worker->>PG: BEGIN; SELECT cities ORDER BY id ASC FOR UPDATE
    Worker->>Worker: Lazy-evaluate Attacker & Defender state to exact T
    Worker->>Combat: ResolveBattle(attacker, defender, terrain, seed)
    Combat-->>Worker: Deterministic BattleReport + Loot + Wounded
    Worker->>PG: Apply casualties, wounded queue, loot, chronicle row; COMMIT
    Worker->>Push: Publish city_delta & battle_report to both players + MCP SSE
```

#### Core Data Schema Overview
- **PostgreSQL (Source of Truth):** `players` (includes `last_human_browser_checkin_at`, `night_watch_start_utc`), `seasons`, `map_tiles` (`q, r, elevation, biome, water_pressure, salinity`), `cities` (`last_computed_at, resources_json, buildings_json, patron_deity`), `armies`, `scheduled_events`, `clay_contracts`, `mcp_seals` (`scopes, caps_json, revoked_at`), `mcp_audit_log`, `king_list_archive`.
- **Redis (Hot Coordination):** `events:shard:{id}` (ZSET scored by `exec_at_ms`), `lease:{player_id}` (TTL/timestamp cache for instant 7-day MCP cutoff checks), `ratelimit:mcp:{player_id}` (Scribe Ink sliding window), `pubsub:shard:{id}` (live UI & MCP SSE broadcast).

### 4.3 Remote MCP Server Specification

*Sumer* exposes an official remote MCP server at `https://mcp.sumer.game/v1/mcp` following the **Model Context Protocol (Streamable HTTP + OAuth 2.1)**:

- **Transport:** Streamable HTTP (`POST` for JSON-RPC requests; `GET` with `Accept: text/event-stream` for live push notifications such as incoming marches, diplomatic tablets, or 48h Throne Lease warnings). Strict `Origin` validation and TLS 1.3 required.
- **Authorization:** OAuth 2.1 with PKCE, Protected Resource Metadata (`RFC 9728`), and Resource Indicators (`RFC 8707`). Tokens carry explicit scopes + `seal_id`.
- **Middleware Verification Chain (Every Request):**
  1. Validate OAuth 2.1 JWT signature & audience (`RFC 8707`).
  2. Check Redis `lease:{player_id}` (fallback PostgreSQL): verify `now - last_human_browser_checkin_at <= 168h`. If expired, reject immediately with `THRONE_SILENT_LEASE_EXPIRED`.
  3. Check tool-level scope against the Seal's configured permissions (if missing, return standard `WWW-Authenticate` insufficient-scope error).
  4. Enforce **Scribe Ink Quota** sliding-window rate limit (reads: 120/min; writes: 20/hour).
  5. Append structured entry to `mcp_audit_log` (tool name, arguments, outcome, resource delta) for the player's in-game Scribe Ledger.

#### Core MCP Surface Preview

| Primitive | Identifier | Required Scope | Description |
| :--- | :--- | :--- | :--- |
| **Resource** | `sumer://empire/overview` | `sumer:read` | Cities, resources, production rates, salinity, active queues, Night Watch status. |
| **Resource** | `sumer://throne/lease` | `sumer:read` | Remaining hours until 7-day human presence cutoff & current Seal permissions. |
| **Resource** | `sumer://map/region/{q}/{r}` | `sumer:read` | Fog-of-war-filtered hex map, river flow rates, visible armies, and neutral shrines. |
| **Resource** | `sumer://chronicle/battles` | `sumer:read` | Structured battle reports and scout logs. |
| **Tool** | `simulate_battle` | `sumer:read` | Runs the exact server combat math on hypothetical armies & terrain (zero state change). |
| **Tool** | `maintain_canals_and_fallow` | `sumer:econ:upkeep` | Drains salinized fields, toggles fallow rotation, repairs canal wear. |
| **Tool** | `dispatch_trade_barge` | `sumer:trade:capped` | Sends Barley/Silver to Dilmun/Elam or alliance markets within user-configured cap. |
| **Tool** | `queue_construction` | `sumer:build` | Queues a building or wall upgrade if resources and build slots permit. |
| **Tool** | `dispatch_army` | `sumer:military:attack` | Sends a military formation on March, Raid, Garrison, or Siege missions (flagged as MCP-originated). |
| **Tool** | `propose_clay_contract` | `sumer:diplomacy` | Drafts or responds to treaties, water-sharing accords, or alliance decrees. |

### 4.4 Frontend & Scalability Targets

- **Browser Client:** TypeScript, React (or Svelte 5) for crisp HUD panels, **PixiJS v8** (WebGPU with automatic WebGL2 fallback) for the isometric city diorama and strategic basin map, Zustand/signals for state syncing over binary/compressed WebSocket deltas.
- **Command Palette (`Ctrl+K` or `/`):** Built-in terminal-style quick bar (`/build granary`, `/send barge dilmun 500 barley`, `/scout 42,-18`) honoring `terminal.army`'s snappy keyboard workflow right inside the visual browser.
- **Shard Sizing & Infrastructure Cost:** A single Season Shard holds **300–1,000 players** on a `120 × 120` hex map (~14,400 tiles). With lazy evaluation, one modest Go + PostgreSQL + Redis node stack handles 10,000+ concurrent players across multiple shards at low hosting cost.

---

## 5. Gameplay Specification

### 5.1 Core Loops & 42-Day Dynasty Season

#### Time-Horizon Loops
- **5-Minute Check-In Loop (Daily Play):** Collect harvests, inspect river flow & salinity warnings, stamp build/unit queues, review your Sukkal's overnight Scribe Ledger, send Dilmun trade barges, coordinate alliance targets.
- **Weekly Strategic Loop:** Sit on the Throne (renews 7-day MCP lease + resolves interactive Court Petition), contest a regional **Me Shrine** or **Humbaba Cedar Expedition**, renegotiate upstream Water Accords, shift expansion outposts.
- **42-Day Dynasty Season Arc (4 Acts):**

| Act | Days | Theme & World State | Key Player Goals |
| :--- | :--- | :--- | :--- |
| **Act I: Dawn of the Reeds** | Days 1–7 | 72-hour New Ruler Peace Shield; lush, unsalinized riverbanks; wandering reed tribes. | Establish irrigation grid, unlock first River Quay, secure initial Copper/Tin imports, join or found a City League. |
| **Act II: Bronze & Blood** | Days 8–24 | Full PvP opens; **Sacred `Me` Shrines** unlock; border tensions erupt over Gu-Edin fertile plains and upstream sluices. | Smelt Bronze armies, capture *Me* tablets, dominate river trade lanes, lead raids on Humbaba's Cedar Forest. |
| **Act III: Wrath of Enlil** | Days 25–35 | Heavy salinization pressures core cities; **Elamite & Gutian Incursions** assault wealthy borders; Nippur's **Ekur Temple** opens for conquest; dark flood omens appear. | Rotate/drain lands or expand north, defend Nippur for Divine Legitimacy, stockpile Cedar & Bitumen for endgame monuments. |
| **Act IV: The Great Deluge** | Days 36–42 | **Rising Floodwaters** submerge Southern Marsh & Lowland hexes day by day (compressing the map); storm clouds darken the sky. | Race to complete a **Tier-7 Great Ziggurat** (Hegemony Victory) OR launch **Ziusudra's Great Barge** carrying **7 Sacred `Me`** (Survival Victory). |

#### Season Victory Conditions & Meta-Progression
A Season Shard ends on **Day 42** (or earlier if a League holds a completed Tier-7 Great Ziggurat for 48 consecutive hours):
1. **Nam-Lugal (Divine Kingship Victory):** An Alliance League completes a **7-Tier Great Ziggurat** (requiring Cedar, Bitumen, Bronze, Silver, and control of Nippur or 3+ *Me*) and defends it for 48 hours.
2. **Ziusudra's Ark (Deluge Survival Victory):** If no Ziggurat stands by Day 42, the Alliance or Coalition that launches the highest-capacity **Great Barge** loaded with the most **Sacred `Me` Tablets** wins the Age.
3. **Permanent Legacy (Non-Pay-to-Win):** Winners and top-performing dynasties are permanently engraved on the **Global Sumerian King List**, unlocking cosmetic Ziggurat glazes (Gold-Leaf, Starlight Lapis, Obsidian-Bitumen), custom Cylinder Seal emblems, and historical titles (`Ensi of the First Flood`) carried into future seasons.

---

### 5.2 Economy, Trade & Soil Salinization

#### Six Core Resources

| Resource | Sumerian Term | Primary Source | Primary Sinks | Strategic Role |
| :--- | :--- | :--- | :--- | :--- |
| **Barley** | *She* | Irrigated Fields | Population growth, Army upkeep, basic trade | Lifeblood of city size & army sustainability; vulnerable to salinity. |
| **Mudbrick** | *Im* | Riverbank Clay Pits & Kilns | All buildings, city walls, Ziggurat tiers | Abundant local backbone of construction. |
| **Reeds & Bitumen** | *Gi / Esir* | Marsh Harvesters & Bitumen Seeps | River barges, canal waterproofing, siege shields, Ark hull | Mobility, naval/river power, and hydraulic engineering. |
| **Bronze** *(Copper + Tin)* | *Zabar* | **Smelted** from Copper (Dilmun Gulf trade) + Tin (Elam highland trade) | Phalanx infantry, Battle-Carts, elite siege gear | **Trade-driven bottleneck!** Forces diplomacy, caravan protection, or port conquest. |
| **Silver** | *Ku-babbar* | Bazaars, River Tolls, Plunder, Tribute | Open Market exchange, Hero hiring, Spy networks, Temple rituals | Flexible liquid wealth; enables asymmetric strategies. |
| **Sacred Cedar** *(Mid/Late)* | *Eren* | Cedar Frontier Expeditions & High-Risk Caravans | Upper Ziggurat tiers, Great Barge (Ark), Royal Palaces | Endgame strategic catalyst that pulls empires out of turtling. |

#### The Hydraulic & Salinization Engine (Signature Economic Mechanic)
Every city has a **Canal Flow (`F`, 0–100)** supplied by its adjacent river hexes and upstream sluices, and a **Soil Salinity (`S`, 0.0–1.0)** per agricultural district:

- **Barley Output Formula:**
  $$\text{Barley/hr} = \text{BaseYield}(\text{Level}) \times \left(0.4 + 0.6 \times \frac{F}{100}\right) \times \left(1 - 0.65 \times S^{1.5}\right)$$
- **Salinity Accumulation:** Intensive irrigation (`F > 60`) increases salinity at `+0.015/day` unless mitigated by **Drainage Canals** (`-0.010/day`) or setting fields to **Fallow/Flush Rotation** (`-0.06/day`, zero harvest while resting).
- **Upstream Water Politics:** Cities on the **Upper Forks** can raise **Diversion Sluices** to boost their own flow by `+20`, reducing downstream regional flow by `-10` across connected tributaries—turning water into an authentic casus belli just like historical Lagash vs. Umma!

---

### 5.3 City Districts, Buildings & Cuneiform Tech Tree

#### Core City Buildings

| Building | Function | Special Interaction |
| :--- | :--- | :--- |
| **Great Ziggurat (`E-temen`)** | City heart, Patron Deity favor, population cap, Wonder tiers in Act IV. | Visually grows tier-by-tier in the isometric diorama; unlocks Patron Blessings. |
| **Canal Sluice & Drainage** | Regulates local `Flow Rate` and counters Soil Salinization. | Upstream sluices impact neighboring river hexes. |
| **Irrigated Barley Terraces** | Produces Barley (*She*). | Can be toggled between *Intensive*, *Balanced*, and *Fallow Flush*. |
| **Brick Kiln & Clay Pit** | Produces Mudbrick (*Im*). | High-level kilns consume Reeds/Bitumen for *Baked Brick* (+30% wall durability). |
| **Bitumen Seep & Reed Yard** | Produces Reeds & Bitumen (*Esir*). | Required to construct River Barges and waterproof flood defenses. |
| **Bronze Foundry (`E-simug`)** | Smelts imported Copper + Tin into Bronze (*Zabar*). | Unlocks elite Phalanx, Battle-Carts, and Bronze Armor upgrades. |
| **River Quay (`Kar`)** | Builds trade & war barges; collects river tolls from passing merchants. | Connects city to the **Dilmun Maritime Trade Lane**. |
| **Edubba (Tablet House)** | Generates **Cuneiform Insight** to research technologies; houses your MCP Scribe ledger. | Increases max queued actions and scout intel fidelity. |
| **Mudbrick Rampart & Gate** | Defensive wall multiplier + garrison capacity. | Visualized around city perimeter; degrades visibly when breached by Sappers. |
| **Underground Vault (`Gagum`)** | Hides a guaranteed percentage of Barley, Brick, and Silver from raiders. | Ensures defeated players always keep rebuilding seed capital. |
| **Temple Infirmary (`Asutu`)** | Recovers wounded soldiers after battles (*Enki's Mercy*). | Higher levels raise recovery rate from `40%` up to `60%` and speed healing. |

#### Cuneiform Tech Tree (4 Schools)
1. **Hydraulics (School of Enki):** *Shaduf Lifts* → *Baked-Brick Levees* → *Deep Drainage Channels* → *Grand Sluice Engineering* → *Ark Hull Waterproofing*.
2. **Metallurgy & War (School of Ningirsu):** *Copper Spearheads* → *Close-Order Phalanx Drill* → *Tin-Bronze Alloying* → *Kunga Hybrid Breeding* → *Sapper Tunnels & Siege Rams*.
3. **Statecraft & Trade (School of Utu):** *Standardized Shekel Weights* → *Cylinder Seal Audits* → *Dilmun Navigation Charts* → *Clay Contract Law* → *Imperial Taxation*.
4. **Astral Divination & Lore (School of Nanna/Inanna):** *Star-Chart Weather Omens* (predicts floods/droughts 24h early) → *Temple Medicine* → *Votive Steles* (morale aura) → *Mastery of the Me*.

---

### 5.4 Military Units & Deterministic Combat Rules

#### Unit Roster & Role Matrix

| Unit | Cost Focus | Speed (Land / River) | Attack / Defense | Counters (1.35×) | Weak Against (0.75×) |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Reed-Shield Levy** | Barley, Reeds | Medium / Fast | 12 / 14 | Slingers, Raiders | Phalanx, Battle-Carts |
| **Phalanx Spearman** *(Shukergallum)* | Bronze, Barley | Slow / Medium | 28 / 38 | **Battle-Carts**, Levies | Archers/Slingers, Marsh Ambush |
| **Slinger & Composite Archer** | Barley, Brick/Bronze | Medium / Fast | 24 / 12 | **Phalanx**, Unarmored | **Battle-Carts**, River Raiders |
| **Kunga Battle-Cart** | Heavy Bronze, Silver | **Fast** / Slow | 46 / 26 | **Archers**, Open-Plain Flanks | **Phalanx** (head-on), Marshes |
| **River War-Barge** *(Magur)* | Bitumen, Bronze | N/A / **3× River** | 30 / 24 | Coastal/Quay Raids, Cargo | Fortified River Chains, Archers |
| **Sapper & Siege Ram** *(Gish-Gid)* | Mudbrick, Bronze | Very Slow / Medium | 10 / 18 *(+120 Wall)* | **City Walls & Sluices** | Any open-field infantry |
| **Sacred Retinue** *(Patron Elite)* | Bronze, Silver, Favor | Medium / Medium | 52 / 48 | Mythic Beasts, Siege Defense | Heavy focus fire (high upkeep) |

#### Deterministic 4-Phase Combat Engine
When an attacking force collides with a defending army or city at exact timestamp `T`:

1. **Modifier Assembly:**
   - **Terrain Modifier:** Alluvial Plain (neutral), Marsh (Battle-Carts `-40%` Atk, Levies/Barges `+20%` Def), River Crossing (Attacker `-25%` unless using War-Barges), City Rampart (Defender `+15%` to `+120%` Def based on Wall Level).
   - **Morale Multiplier (`M`):** Base `1.00`, modified by **Lugal's Gaze** (`+0.10` if human-ordered in browser within 12h), Patron Deity blessing (`+0.05–0.10`), Supply/Barley shortage (`-0.20`), and Hero presence (`+0.10`).
   - **Watch of Nanna (Night Watch):** If defender's Night Watch is active, defender Wall bonus increases by `+50%` and loot cap drops by `75%`.
2. **Phase 1 — Skirmish & Volley:** Archers/Slingers and Rampart towers fire first at `100%` power before melee contact.
3. **Phase 2 — Battle-Cart Shock:** Kunga Battle-Carts charge enemy ranged/flank lines (blunted if Defender Phalanx makes up `>= 35%` of front rank).
4. **Phase 3 — Phalanx Clash & Siege:** Close-order infantry grind using the counter matrix (`1.35×` / `0.75×`); Sappers apply structural damage directly to Ramparts (`WallDamage = SapperPower × 1.0`, reducing Wall bonus for subsequent rounds).
5. **Phase 4 — Resolution, Wounded Recovery & Plunder:**
   - Let $R = \frac{\text{Power}_{\text{winner}}}{\text{Power}_{\text{loser}}} \ge 1.0$. Damage converts to casualties via smooth, monotonic Lanchester-blended curves (preventing both bloodless stomps and absurd 100-to-0 wipes in close fights):
     $$\text{Loss}_{\text{loser}} = \min\!\left(0.85,\; 0.30 + 0.55 \cdot \left(1 - R^{-0.85}\right)\right)$$
     $$\text{Loss}_{\text{winner}} = 0.30 \cdot R^{-1.35}$$
     *Worked Reference Points:* Even fight ($R=1.0$): `30%` vs `30%` casualties · Solid victory ($R=1.5$): `46%` loser vs `17%` winner · Decisive 2:1 ($R=2.0$): `55%` loser vs `12%` winner · Overwhelming 4:1 ($R=4.0$): `68%` loser vs `5%` winner.
   - **Enki's Mercy (Wounded Recovery):** `40%–60%` of defending casualties (and `25%` of attacking casualties if retreating safely) enter the **Temple Infirmary** as wounded rather than dying permanently, healing over 6–18 hours for a modest Barley cost.
   - **Plunder:** Surviving winning units carry loot up to their cargo capacity, strictly respecting the defender's **Underground Vault** floor and Night Watch loot shield.

---

### 5.5 Offline Protection, Anti-Snowball & Catch-Up Systems

1. **Watch of Nanna (Personal 8-Hour Night Shield):** Each player picks an 8-hour sleep/work window (e.g., `23:00–07:00` local time; adjustable once every 7 days with a 48h lock-in). Attacks timed to land during this window incur **+100% march duration** (giving defenders/allies ample reaction time), **+50% wall defense**, and **-75% plunderable loot**.
2. **Anti-Zeroing Guarantee:** A player's **Capital City** cannot be razed or permanently annexed—only vassalized (paying a modest 10% barley/silver tribute for 48h, breakable via rebellion) or plundered above Vault floors. Outer colonies/outposts *are* fully conquerable, keeping territorial warfare fierce without deleting a player's season!
3. **Late-Joiner "Fertile Silt" Buff:** Players joining a shard between Days 4 and 18 receive temporary `+50%` construction speed, 72h Peace Shield, and untouched alluvial river hexes so mid-season joiners stay competitive.
4. **Hegemony Friction:** The top 3 City Leagues in Season Hegemony automatically draw higher-intensity **Elamite & Gutian NPC Incursions** in Act III and increased upkeep on distant garrisons—forcing empires to defend logistics rather than steamroll smaller neighbors.

---

### 5.6 Diplomacy, Clay Contracts & City Leagues

- **City Leagues (Alliances):** Capped at **25 city-states** per League (preventing 200-player mega-blocs from swallowing a whole shard). Leagues share river-barge toll exemptions, joint garrison defense, and a shared **League Treasury** for Ziggurat/Ark megaprojects.
- **Binding Clay Contracts:** Bilateral agreements stamped in-game with explicit durations (3–14 days):
  - *Non-Aggression Pact (NAP)*
  - *Water-Sharing Accord* (locks upstream sluice gates from choking downstream allies)
  - *River Toll Charter* (free passage through fortified Quays)
  - *Tribute Vassalage* (protection in exchange for 10% barley/silver)
- **Utu's Disfavor (Oath-Breaker Penalty):** Breaking an active Clay Contract before expiry is *allowed* (betrayal is part of grand strategy!), but triggers a 48-hour global broadcast (*"Umma shattered its Clay Seal with Lagash!"*) and `-20%` Dilmun/NPC market rates while Utu's judgment lasts.

---

## 6. Storytelling, World Building & Map Design

### 6.1 Opening Sequence & Patron Deities

When a player enters a fresh Season Shard, they experience a tight, atmospheric **3-minute playable prologue** framed like a clay prism unrolling:

> *"When the kingship descended from heaven, the marsh waters parted. Between the Two Rivers rose a mound of sun-baked silt. Your scribe places a wet clay tablet before you. Stamp your seal, Ensi—for the waters remember who built, and who washed away."*

1. **Choose Your City Origin & Patron Deity** (6 playable archetypes; balanced asymmetric flavors):
   - **Enki (Lord of the Abzu — Eridu Tradition):** `-25%` Soil Salinization rate, cheaper Drainage & River Barges, start with bonus *Hydraulics* tablet.
   - **Inanna (Queen of Heaven & War — Uruk Tradition):** `+15%` Hero & Sacred Retinue strength, faster *Me* decree capture, bonus diplomatic espionage speed.
   - **Enlil (Lord of Wind & Command — Nippur Tradition):** `+15%` Legitimacy generation, cheaper Ziggurat tiers, stronger Mudbrick Ramparts.
   - **Utu (Sun Judge of Trade — Sippar/Larsa Tradition):** `+20%` Dilmun/Elam trade yield, lower market fees, stronger Clay Contract oaths.
   - **Nanna (Moon Shepherd — Ur Tradition):** Extended **Watch of Nanna** (+1h Night Shield), cheaper Temple Infirmary healing, early weather/flood omens.
   - **Ningirsu (Thunder Plough & Spear — Lagash Tradition):** `+12%` Phalanx Spearman defense, faster border canal construction, bonus loot vs. NPC raiders.
2. **Meet Your Sukkal (AI Vizier Onboarding):** Your visual Scribe character introduces the Throne Room. Players can immediately play 100% manually OR click **"Carve Cylinder Seal (MCP)"** to copy an OAuth/MCP config snippet for Claude/Cursor/local agent with one click, choosing **Royal Scribe (Default)** or custom scopes.

### 6.2 Dual-Layer Story Architecture

*Sumer* weaves authored mythic drama with emergent player history so no two seasons read the same:

- **Layer 1 — The Four-Act Mythic Chronicle (Authored):** Every 3–5 days, a world-wide **Cuneiform Omen** arrives from the priests of Nippur (short, punchy 3-sentence mythic dispatches illustrated with carved pixel-relief banners), advancing the arc from *First Settlement* → *Rivalry of the Me* → *Wrath of the Mountain Tribes* → *The Whisper Through the Reed Wall (Great Flood)*.
- **Layer 2 — The Living Stele & King List (Emergent):** The server tracks major milestones—biggest battle, first damming crisis, first stolen *Me*, biggest oath-break, Ziggurat architect—and auto-generates an illustrated **Season Stele Chronicle** (inspired by the *Stele of the Vultures*) that every player can browse and share after Day 42.

### 6.3 World Geography & Hydrological Map Topology

Each Season Shard is a **`120 × 120` Hexagonal Alluvial Basin** modeled on ancient southern Mesopotamia, with the **Euphrates** (western meandering trade artery) and **Tigris** (eastern faster, flood-prone military artery) flowing strictly **North-West → South-East** into the **Persian Gulf**:

```mermaid
flowchart TD
    NORTH["Northern Rim: Cedar Frontier & Mountain Passes\n(Humbaba Boss Expeditions • Timber Caravans)"]
    FORKS["Zone 1: The Upper Forks (Kish & Sippar)\nControls Headwater Sluices • Stone & Silver Roads"]
    HEART["Zone 2: The Sacred Heartland (Nippur & Shuruppak)\nNeutral Ekur Sanctuary • High Legitimacy • Flood Warning Shrines"]
    PLAINS["Zone 3: The Contested Plains (Lagash, Umma, Gu-Edin)\nRichest Barley Fields • High Salinization Risk • Intense PvP"]
    MARSH["Zone 4: Great Metropolises & Marshes (Uruk & Eridu)\nAmphibious Reed Maze • Hidden Me Shrines • Bitumen Seeps"]
    GULF["Zone 5: Gulf Coast & Foreign Rim (Ur, Dilmun Gate, Elam Hills)\nCopper/Tin Sea Trade • Elamite Raids • First to Flood in Act IV"]

    NORTH --> FORKS
    FORKS -->|Euphrates & Tigris Flow| HEART
    FORKS -->|Eastern Tributaries| PLAINS
    HEART --> PLAINS
    HEART --> MARSH
    PLAINS --> MARSH
    MARSH --> GULF
    GULF -.->|Days 36-42 Rising Deluge| MARSH
```

- **Hydrological Propagation:** Every river and player-dug canal hex carries a live `water_pressure` scalar updated whenever upstream sluices change or seasonal snowmelt/drought hits.
- **High-Ground Elevation:** Every hex has an `elevation` (0–5). Marshes (`0–1`) are rich in Reeds/Bitumen early on, while Foothills & Ziggurat Mounds (`3–5`) stay dry longest during the **Act IV Deluge**!

### 6.4 Major Seasonal & Dynamic World Events

| Event Name | Timing | Type | Gameplay & Narrative Impact |
| :--- | :--- | :--- | :--- |
| **1. Inanna's Boat of Heaven** | Day 10 & Day 22 | PvP Escort / Capture | A mythic golden barge carrying **3 Sacred `Me` Tablets** departs Eridu up the Euphrates toward Uruk/Nippur. Alliances deploy River War-Barges to intercept or escort it for massive season buffs. |
| **2. The Gu-Edin Drought** | Mid Act II (Dynamic) | Ecological / Diplomatic | Euphrates snowmelt drops `30%` for 72 hours. Upstream sluice hoarding sparks immediate Water-Sharing diplomacy or canal wars. |
| **3. Humbaba's Cedar Expedition** | Days 16–32 (Recurring) | Co-op / Competitive PvE | The giant guardian Humbaba stalks the northern Cedar Forest. Players send Hero-led armies to fell sacred **Cedar** needed for upper Ziggurat tiers and Arks; last-hit & damage-share rewards spark tense frontier ambushes. |
| **4. Theft of the Tablets (Anzu Storm)** | Day 26 | World Boss | The lion-headed storm eagle **Anzu** steals the *Tablets of Destiny* from Nippur, scrambling weather omens and cutting Astral buffs until allied archers/heroes bring Anzu down. |
| **5. The Elamite & Gutian Incursion** | Days 28–34 | Anti-Snowball PvE | Mountain warbands spill out of the eastern Zagros passes, preferentially raiding the richest high-hegemony cities—giving mid-tier alliances breathing room and counter-attack openings. |
| **6. The Seven-Day Great Deluge** | Days 36–42 | Season Climax | Enki whispers through the reed walls on Day 34. Starting Day 36, floodwaters surge north from the Gulf (`Elevation 0 → 1 → 2`), submerging lowland farms and funneling surviving armies into epic clashes around dry Ziggurats and Great Barges. |

---

## 7. Theme & Art Direction

### 7.1 Selected Art Pipeline: Voxel-Sculpted, Pixel-Rendered Isometric 2.5D

*Sumer* commits to a **Voxel-Sculpted, Pixel-Rendered Isometric 2.5D** pipeline (`MagicaVoxel → Orthographic Spritesheets + Normal Maps in PixiJS v8`), chosen over pure hand-drawn 2D pixel art and live 3D WebGPU voxels for the best balance of visual craft, authoring velocity, and always-open browser performance:

| Approach | Visual Feel | Browser Performance | Asset Authoring Speed | Verdict |
| :--- | :--- | :--- | :--- | :--- |
| **Pure Hand-Drawn 2D Pixel Art** *(PixiJS)* | Nostalgic 16-bit/32-bit charm (*Songs of Conquest*, *Into the Breach*). | Excellent (60 FPS on any phone/laptop). | Slow—drawing 4-angle buildings, shadows, and animations by hand is bottlenecked. | Rejected (art bottleneck). |
| **Live 3D Voxel Engine** *(Three.js WebGPU)* | Playful 360° rotatable diorama (*Kingdoms and Castles*). | Moderate—requires chunk meshing & `InstancedMesh`; higher battery/GPU draw on pinned browser tabs; Safari/older mobile WebGPU gaps. | Fast modeling in MagicaVoxel; easy procedural palettes. | Rejected (battery/compatibility overhead). |
| **SELECTED: Voxel-Sculpted, Pixel-Rendered Isometric 2.5D** *(MagicaVoxel → Orthographic Spritesheets + Normal Maps in PixiJS v8)* | **Best of both worlds:** chunky stepped-brick Sumerian Ziggurats with razor-sharp pixel outlines, warm sunlit shadows, and zero 3D blur. | **Blazing fast:** `<1.5s` cold load, 5,000+ animated barges/units at 60 FPS, tiny GPU/battery usage for always-open tabs. | **Fast & consistent:** sculpt once in MagicaVoxel, batch-render 4 isometric angles + pixel-snapped outlines + normal maps for dynamic sun/torch lighting. | **Locked Baseline** for v1.1. |

![Sumerian City-State Voxel-Pixel Diorama Concept](assets/concept-city-diorama.png)

### 7.2 Color Palette & UI/UX Aesthetic

#### Authentic Mesopotamian Palette ("Sun-Baked Clay, Lapis & Gold")

| Swatch Name | Hex Code | Usage |
| :--- | :--- | :--- |
| **Sun-Baked Mudbrick** | `#C89258` / `#9A6338` | City walls, ziggurat terraces, warm architectural highlights & shadows. |
| **Sacred Lapis Lazuli** | `#1D3E8A` / `#3B6FD4` | Glazed temple gates, royal banners, MCP Vizier arcane/scribe glow. |
| **Euphrates Silt-Teal** | `#2E6F73` / `#4FA3A5` | Rivers, irrigated canals, Deluge floodwaters. |
| **Irrigated Barley-Green** | `#6E8F3D` / `#A8B84E` | Healthy farmland, date palm groves, marsh reeds. |
| **Alkaline Salt-Crust** | `#E8DFCE` | Visual overlay on salinized fields—players literally *see* salt choking their crops! |
| **Burnished Bronze & Gold** | `#D9A441` | Elite phalanx shields, battle-cart rims, victory crowns, active buttons. |
| **Bitumen Obsidian** | `#1E1B18` | Deep UI slate backdrop, night shadows, waterproof barge hulls, cuneiform ink. |

#### UI/UX Philosophy: "Tactile Clay Meets Terminal Speed"
- **Minimal, Clean HUD:** Top resource bar modeled as recessed clay-tablet compartments with live ticking numbers; bottom-left collapsible **Cuneiform Mini-Log**; bottom-right **Throne & Sukkal Status Medallion** (showing green/amber/red ring for the 7-day MCP presence lease!).
- **Dual Input Ergonomics:** Click-and-drag everything visually on the isometric map **OR** hit `/` anywhere to open the snappy **Command Palette** (`/barge ur dilmun`, `/watch 23:00`, `/seal status`, `/sim`)—giving `terminal.army` fans instant muscle-memory satisfaction inside a rich visual world.

![Two-Rivers Strategic Basin Map Concept](assets/concept-world-map.png)

### 7.3 Character & Mythic Roster

![Sumerian Characters, Units & Mythic Roster Concept](assets/concept-characters-sukkal.png)

| Character / Archetype | Visual Silhouette (Voxel-Pixel) | Role in Game & Story |
| :--- | :--- | :--- |
| **The Lugal / Ensi (Player)** | Tall royal mantle trimmed in gold, horned or fleece cap, ceremonial mace, customizable lapis/carnelian banner. | Your avatar in the Throne Room and diplomacy portraits. |
| **The Sukkal (Your MCP AI Vizier)** | Hooded robe with lapis trim, holding a reed stylus and a glowing engraved clay prism. **Visual state mirrors MCP status:** calm blue glow (*Royal Scribe*), fiery gold aura (*Full Proxy*), dormant cracked clay statue (*7-Day Lease Expired!*). | Bridges lore and tech; narrates your overnight Scribe Audit Ledger. |
| **Phalanx Captain** | Rectangular riveted leather-and-bronze body shield, conical copper helmet, long *shukergallum* spear. | Frontline anchor on the map and Stele Battle replays. |
| **Kunga Cart-Driver** | Chunky 4-wheeled solid-wood battle-cart pulled by twin harnessed *kunga* hybrids, driver + javelinier. | High-impact visual shock troop across open alluvial plains. |
| **Dilmun Sea Merchant** | Wide-brimmed reed sun-hat, striped wool tunic, wide-bellied bitumen-sealed merchant boat loaded with copper ingots. | Represents active trade routes and maritime markets. |
| **Gilgamesh / Enkidu Archetype Heroes** | Distinct named Seasonal Champions recruitable via Silver + Quests; carry unique formation passive auras. | Lead expeditions into the Cedar Forest or rally city defenses. |
| **Humbaba & Anzu (Mythic Bosses)** | Towering cedar-bark mask giant (Humbaba) and colossal lapis-feathered lion-headed eagle (Anzu). | Seasonal map landmarks and alliance raid objectives. |

### 7.4 Key Scenes & Visual Composition

1. **The Living City-State Diorama:** Isometric close-up of your capital. Citizens carry barley baskets from green terraces to mudbrick granaries; canal water shimmers and visibly shifts toward pale salt-crust if neglected; the stepped Ziggurat rises physically tier-by-tier from a humble shrine to a sky-piercing lapis monument.
2. **The Two-Rivers Basin Map:** Seamless zoom-out from your city into the `120 × 120` hex alluvial valley. Animated river currents flow north-to-south; dotted ochre caravan lines link cities to Dilmun and Elam; marching phalanx blocks and river barges glide in real time; fog-of-war looks like unsculpted raw parchment/clay edges.
3. **The Throne Room & Scribe Sanctum:** Warm torchlit mudbrick hall where your **Lugal** sits opposite your **Sukkal**. Houses the weekly **Break the Clay Seal** human check-in ritual, interactive Court Petitions, the **MCP Scope Matrix** toggle board, and the scrollable **Scribe Audit Ledger**.
4. **The Stele Battle Chronicle:** Instead of a dry text-only table (though raw numbers are one click away!), every battle can be watched as a 15-second horizontal carved **Sumerian Relief Frieze** (echoing the *Stele of the Vultures*), animating Volley → Battle-Cart Charge → Phalanx Clash → Plunder!
5. **The Great Deluge Finale (Days 36–42):** Dramatic atmospheric shift—the warm ochre sky turns storm-lapis with animated diagonal pixel rain, torch braziers ignite atop every Ziggurat, and rising turquoise flood tiles visibly swallow abandoned lowland ruins as alliances make their final stand.

---

## 8. Implementation Roadmap & Locked Decisions

### 8.1 Phased Build Plan (Actionable for `sumer-civilization`)

| Phase | Target Scope | Concrete Deliverables |
| :--- | :--- | :--- |
| **Phase 0: Core Engine & Simulation Spike** *(Weeks 1–3)* | Backend simulation & math validation | Go monorepo scaffold, PostgreSQL schema, Redis ZSET event queue, Lazy Economy Evaluator (with Salinization), Deterministic Combat Engine unit tests, and REST simulation harness. |
| **Phase 1: MCP "Sukkal" Gateway** *(Weeks 4–5)* | Signature differentiator early | Streamable HTTP MCP server in Go, OAuth 2.1 + PKCE scoped tokens, **7-Day Human Presence Lease** enforcement, Scribe Audit Ledger, `simulate_battle` + `Royal Scribe` tools tested with real AI agents. |
| **Phase 2: Isometric Browser Client** *(Weeks 6–10)* | Playable visual vertical slice | TypeScript + PixiJS v8 isometric renderer, first voxel-sculpted/pixel-rendered Sumerian tileset (Ziggurat, Canals, Barley, Barges, Phalanx), `/` Command Palette, WebSocket live sync, Throne Room check-in UI. |
| **Phase 3: Closed Seasonal Alpha** *(Weeks 11–14)* | 50–100 player 14-day accelerated test shard | Full Two-Rivers map generator, Watch of Nanna night shields, Dilmun/Elam trade loop, Clay Contracts, 2 World Events (*Boat of Heaven* + *Accelerated Deluge*), balance telemetry. |
| **Phase 4: Public Season 1 Launch** *(Weeks 15–18)* | Full 42-day Dynasty Season | All 6 Patron Deities, Stele Battle Chronicle replay UI, Humbaba/Anzu expeditions, permanent *Sumerian King List* archive, cosmetic legacy rewards. |

### 8.2 Locked Baseline Decisions (v1.1)

| Decision Area | Locked Choice |
| :--- | :--- |
| **Title & Lore** | **SUMER: River of Decrees** — Historical-Mythic Early Bronze Age Mesopotamia. |
| **Client Surface** | **Browser-only** (Desktop & Mobile web client with built-in `/` Command Palette) + **Remote MCP Server**. |
| **Art Pipeline** | **Voxel-Sculpted, Pixel-Rendered Isometric 2.5D** (`MagicaVoxel → PixiJS v8`). |
| **Season Length** | **42-Day Dynasty Seasons** (4 authored acts culminating in the Seven-Day Great Deluge). |
| **MCP Tradeoff Model** | Full player-defined permissions (defaulting to **Royal Scribe**), hard **7-day human browser check-in cutoff**, `+10% Lugal's Gaze` live-human morale bonus, *"Ruled by the Sukkal"* spy tag, Scribe Ink rate limits, and zero extra resource tithe. |
| **Technical Stack** | **Go** backend + **PostgreSQL 16** + **Redis 7** + **TypeScript / React HUD / PixiJS v8** + **Streamable HTTP OAuth 2.1 MCP Gateway**. |
