# SUMER: River of Decrees (`sumer-civilization`)

A historical-mythic, persistent seasonal multiplayer browser strategy game set in Early Bronze Age Mesopotamia—featuring hydrological river/canal warfare, soil salinization economics, voxel-sculpted pixel-rendered isometric 2.5D visuals (PixiJS v8), and native **Remote MCP AI Vizier (`Sukkal`)** co-play tethered to a ruthless **7-day human presence cutoff**.

## Quickstart (One Command)

```bash
docker compose up --build
```

Then open **[http://localhost:5173](http://localhost:5173)** in your browser:
- **Browser Client & Isometric Diorama:** `http://localhost:5173` (press `/` anywhere for the Decree Command Palette)
- **Go Backend API & WebSocket:** `http://localhost:8080`
- **Remote MCP "Sukkal" Endpoint:** `http://localhost:5173/v1/mcp` (or `http://localhost:8080/v1/mcp`)
- **OAuth 2.1 Protected Resource Metadata:** `http://localhost:8080/.well-known/oauth-protected-resource`

### Local Development Mode (Hot Reload)

```bash
make infra          # Starts PostgreSQL 16 + Redis 7 in Docker
make dev-backend    # Runs Go server on :8080
make dev-frontend   # Runs Vite dev server on :5173
make test           # Runs Go -race tests + frontend TypeScript/Vite build
make verify-visual  # Runs Brave Browser Playwright E2E + MCP visual audit
```

## Connecting an AI Agent via MCP (`Sukkal`)

1. Open **Throne & MCP** inside the game.
2. Mint a **Cylinder Seal** (defaults to **Tier 1: Royal Scribe** — reads + routine canal/fallow upkeep + capped Dilmun barges; configurable up to **Tier 3: Sovereign Proxy**).
3. Paste the generated JSON snippet into Claude, Cursor, or any Streamable HTTP MCP client:

```json
{
  "mcpServers": {
    "sumer-sukkal": {
      "url": "http://localhost:8080/v1/mcp",
      "headers": {
        "Authorization": "Bearer sumer_seal_..."
      }
    }
  }
}
```

> **The Seven-Day Silent Throne Rule:** Every Cylinder Seal is coupled to a server-enforced 168-hour human presence lease. If you do not log into the browser client and stamp the Clay Seal in the Throne Room within 7 days, all MCP calls immediately return `403 THRONE_SILENT_LEASE_EXPIRED` until you return.

## Documentation & Visuals

- **[Game Design Document (v1.1 — Locked Baseline)](docs/GAME_DESIGN_DOCUMENT.md)**
- **Concept Art:** [City-State Diorama](docs/assets/concept-city-diorama.png) · [Two-Rivers Basin Map](docs/assets/concept-world-map.png) · [Characters & Mythic Roster](docs/assets/concept-characters-sukkal.png)
- **Live Browser Verification Screenshots:** [docs/verification-screenshots/](docs/verification-screenshots/)
