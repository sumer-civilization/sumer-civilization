package api

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"strings"
	"sync"
	"time"

	"github.com/gorilla/websocket"

	"github.com/yusufpapurcu/sumer-civilization/backend/internal/engine"
	"github.com/yusufpapurcu/sumer-civilization/backend/internal/game"
	"github.com/yusufpapurcu/sumer-civilization/backend/internal/mcp"
	"github.com/yusufpapurcu/sumer-civilization/backend/internal/store"
)

type Server struct {
	Engine     *engine.Engine
	MCP        *mcp.Server
	CORSOrigin string
	upgrader   websocket.Upgrader
	wsMu       sync.Mutex
	wsClients  map[*websocket.Conn]string // conn -> playerID
}

func NewServer(eng *engine.Engine, mcpSrv *mcp.Server, corsOrigin string) *Server {
	s := &Server{
		Engine:     eng,
		MCP:        mcpSrv,
		CORSOrigin: corsOrigin,
		wsClients:  make(map[*websocket.Conn]string),
		upgrader: websocket.Upgrader{
			CheckOrigin: func(r *http.Request) bool { return true },
		},
	}
	return s
}

func (s *Server) StartPubSubFanout(ctx context.Context) {
	sub := s.Engine.Store.Redis.Subscribe(ctx, store.PubSubChannel)
	defer sub.Close()
	ch := sub.Channel()
	for {
		select {
		case <-ctx.Done():
			return
		case msg := <-ch:
			s.broadcastWS([]byte(msg.Payload))
		}
	}
}

func (s *Server) broadcastWS(payload []byte) {
	s.wsMu.Lock()
	defer s.wsMu.Unlock()
	for conn := range s.wsClients {
		_ = conn.SetWriteDeadline(time.Now().Add(3 * time.Second))
		if err := conn.WriteMessage(websocket.TextMessage, payload); err != nil {
			_ = conn.Close()
			delete(s.wsClients, conn)
		}
	}
}

func (s *Server) Handler() http.Handler {
	mux := http.NewServeMux()

	// Health & Discovery
	mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, http.StatusOK, map[string]any{"status": "ok", "game": "SUMER: River of Decrees"})
	})
	mux.HandleFunc("GET /.well-known/oauth-protected-resource", s.MCP.HandleProtectedResourceMetadata)

	// Remote MCP Streamable HTTP Endpoint
	mux.HandleFunc("/v1/mcp", s.MCP.HandleMCP)

	// WebSocket Live Sync
	mux.HandleFunc("GET /ws", s.handleWS)

	// Static Game Catalog (Deities, Buildings, Techs, Units, MCP Tiers)
	mux.HandleFunc("GET /api/v1/catalog", s.handleCatalog)

	// Auth
	mux.HandleFunc("POST /api/v1/auth/register", s.handleRegister)
	mux.HandleFunc("POST /api/v1/auth/login", s.handleLogin)

	// Authenticated Browser Routes
	mux.HandleFunc("GET /api/v1/me", s.auth(s.handleMe))
	mux.HandleFunc("POST /api/v1/throne/checkin", s.auth(s.handleThroneCheckin))
	mux.HandleFunc("POST /api/v1/throne/simulate-expiry", s.auth(s.handleSimulateExpiry))
	mux.HandleFunc("POST /api/v1/player/night-watch", s.auth(s.handleNightWatch))

	// World & Map
	mux.HandleFunc("GET /api/v1/world/map", s.auth(s.handleWorldMap))
	mux.HandleFunc("GET /api/v1/world/cities", s.auth(s.handleWorldCities))
	mux.HandleFunc("GET /api/v1/world/chronicle", s.auth(s.handleChronicle))
	mux.HandleFunc("GET /api/v1/world/king-list", s.auth(s.handleKingList))

	// City Actions
	mux.HandleFunc("POST /api/v1/cities/{cityId}/upgrade", s.auth(s.handleUpgrade))
	mux.HandleFunc("POST /api/v1/cities/{cityId}/train", s.auth(s.handleTrain))
	mux.HandleFunc("POST /api/v1/cities/{cityId}/research", s.auth(s.handleResearch))
	mux.HandleFunc("POST /api/v1/cities/{cityId}/hydrology", s.auth(s.handleHydrology))
	mux.HandleFunc("POST /api/v1/cities/{cityId}/trade", s.auth(s.handleTrade))
	mux.HandleFunc("POST /api/v1/cities/{cityId}/heal", s.auth(s.handleHeal))

	// Military & Battle Simulator
	mux.HandleFunc("POST /api/v1/military/dispatch", s.auth(s.handleDispatchArmy))
	mux.HandleFunc("POST /api/v1/military/simulate", s.auth(s.handleSimulateBattle))
	mux.HandleFunc("GET /api/v1/military/battles", s.auth(s.handleListBattles))

	// Diplomacy & Court Petitions
	mux.HandleFunc("GET /api/v1/diplomacy/contracts", s.auth(s.handleListContracts))
	mux.HandleFunc("POST /api/v1/diplomacy/contracts", s.auth(s.handleProposeContract))
	mux.HandleFunc("POST /api/v1/diplomacy/contracts/{contractId}/break", s.auth(s.handleBreakContract))
	mux.HandleFunc("GET /api/v1/throne/petitions", s.auth(s.handleListPetitions))
	mux.HandleFunc("POST /api/v1/throne/petitions/{petitionId}/resolve", s.auth(s.handleResolvePetition))

	// MCP Cylinder Seal Management (Browser UI)
	mux.HandleFunc("GET /api/v1/mcp/seals", s.auth(s.handleListSeals))
	mux.HandleFunc("POST /api/v1/mcp/seals", s.auth(s.handleMintSeal))
	mux.HandleFunc("PUT /api/v1/mcp/seals/{sealId}", s.auth(s.handleUpdateSeal))
	mux.HandleFunc("DELETE /api/v1/mcp/seals/{sealId}", s.auth(s.handleRevokeSeal))
	mux.HandleFunc("GET /api/v1/mcp/audit", s.auth(s.handleMCPAudit))

	return s.corsMiddleware(mux)
}

func (s *Server) corsMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		origin := r.Header.Get("Origin")
		if origin == "" {
			origin = "*"
		}
		w.Header().Set("Access-Control-Allow-Origin", origin)
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, PUT, DELETE, OPTIONS")
		w.Header().Set("Access-Control-Allow-Headers", "Content-Type, Authorization")
		if r.Method == http.MethodOptions {
			w.WriteHeader(http.StatusNoContent)
			return
		}
		next.ServeHTTP(w, r)
	})
}

type authedHandler func(w http.ResponseWriter, r *http.Request, p *store.Player)

func (s *Server) auth(fn authedHandler) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		token := strings.TrimPrefix(r.Header.Get("Authorization"), "Bearer ")
		p, err := s.Engine.AuthenticateSession(r.Context(), strings.TrimSpace(token))
		if err != nil {
			writeErr(w, http.StatusUnauthorized, "unauthorized")
			return
		}
		fn(w, r, p)
	}
}

func (s *Server) handleWS(w http.ResponseWriter, r *http.Request) {
	token := r.URL.Query().Get("token")
	p, err := s.Engine.AuthenticateSession(r.Context(), token)
	if err != nil {
		http.Error(w, "unauthorized", http.StatusUnauthorized)
		return
	}
	conn, err := s.upgrader.Upgrade(w, r, nil)
	if err != nil {
		return
	}
	s.wsMu.Lock()
	s.wsClients[conn] = p.ID
	s.wsMu.Unlock()

	defer func() {
		s.wsMu.Lock()
		delete(s.wsClients, conn)
		s.wsMu.Unlock()
		_ = conn.Close()
	}()
	for {
		if _, _, err := conn.ReadMessage(); err != nil {
			return
		}
	}
}

func (s *Server) handleCatalog(w http.ResponseWriter, r *http.Request) {
	bList := make([]game.BuildingSpec, 0, len(game.Buildings))
	for _, bt := range game.BuildingOrder() {
		bList = append(bList, game.Buildings[bt])
	}
	uList := make([]game.UnitSpec, 0, len(game.Units))
	for _, ut := range game.UnitOrder() {
		uList = append(uList, game.Units[ut])
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"deities":     game.DeityList(),
		"buildings":   bList,
		"techs":       game.TechCatalog,
		"units":       uList,
		"mcp_scopes":  mcp.AllScopes,
		"mcp_presets": mcp.TierPresets,
	})
}

func (s *Server) handleRegister(w http.ResponseWriter, r *http.Request) {
	var in engine.RegisterInput
	if err := json.NewDecoder(r.Body).Decode(&in); err != nil {
		writeErr(w, http.StatusBadRequest, "invalid json")
		return
	}
	p, c, token, err := s.Engine.RegisterPlayer(r.Context(), in)
	if err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	lease, _ := s.Engine.GetLeaseStatus(r.Context(), p.ID)
	writeJSON(w, http.StatusCreated, map[string]any{
		"token":  token,
		"player": p,
		"city":   c,
		"lease":  lease,
	})
}

func (s *Server) handleLogin(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Username string `json:"username"`
		Password string `json:"password"`
	}
	if err := json.NewDecoder(r.Body).Decode(&in); err != nil {
		writeErr(w, http.StatusBadRequest, "invalid json")
		return
	}
	p, token, err := s.Engine.LoginPlayer(r.Context(), in.Username, in.Password)
	if err != nil {
		writeErr(w, http.StatusUnauthorized, "invalid credentials")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"token": token, "player": p})
}

func (s *Server) handleMe(w http.ResponseWriter, r *http.Request, p *store.Player) {
	ctx := r.Context()
	cities, _ := s.Engine.GetPlayerCities(ctx, p.ID)
	events, _ := s.Engine.ListPendingEvents(ctx, p.ID)
	lease, _ := s.Engine.GetLeaseStatus(ctx, p.ID)
	season, _ := s.Engine.GetSeason(ctx)
	petitions, _ := s.Engine.ListPetitions(ctx, p.ID)
	seals, _ := s.MCP.ListSeals(ctx, p.ID)
	audit, _ := s.MCP.ListAuditLog(ctx, p.ID)
	nightWatchNow := game.IsNightWatchActive(p.NightWatchStartUTC, game.Deities[p.PatronDeity].NightWatchBonusHours, s.Engine.Now())

	// Also include computed next-level upgrade costs for the capital city
	upgradeMeta := map[game.BuildingType]any{}
	if len(cities) > 0 {
		capCity := cities[0]
		for _, bt := range game.BuildingOrder() {
			lvl := capCity.Buildings[bt]
			spec := game.Buildings[bt]
			next := lvl + 1
			upgradeMeta[bt] = map[string]any{
				"level":        lvl,
				"max_level":    spec.MaxLevel,
				"next_cost":    game.BuildingUpgradeCost(bt, next, capCity.PatronDeity),
				"next_seconds": game.BuildingUpgradeSeconds(bt, next),
			}
		}
	}

	writeJSON(w, http.StatusOK, map[string]any{
		"server_time":       s.Engine.Now(),
		"season":            season,
		"player":            p,
		"night_watch_now":   nightWatchNow,
		"cities":            cities,
		"upgrade_meta":      upgradeMeta,
		"pending_events":    events,
		"lease":             lease,
		"petitions":         petitions,
		"mcp_seals":         seals,
		"mcp_audit":         audit,
	})
}

func (s *Server) handleThroneCheckin(w http.ResponseWriter, r *http.Request, p *store.Player) {
	lease, err := s.Engine.HumanThroneCheckin(r.Context(), p.ID)
	if err != nil {
		writeErr(w, http.StatusInternalServerError, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"lease": lease, "message": "Clay Seal stamped. 168-hour Royal Mandate renewed."})
}

func (s *Server) handleSimulateExpiry(w http.ResponseWriter, r *http.Request, p *store.Player) {
	// Allows testing the ruthless 7-day MCP cutoff immediately in local dev/demo!
	expiredTime := s.Engine.Now().Add(-169 * time.Hour)
	lease, err := s.Engine.SetPlayerCheckinAt(r.Context(), p.ID, expiredTime)
	if err != nil {
		writeErr(w, http.StatusInternalServerError, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"lease": lease, "message": "Simulated 7+ days of ruler absence. MCP access is now severed."})
}

func (s *Server) handleNightWatch(w http.ResponseWriter, r *http.Request, p *store.Player) {
	var in struct {
		StartHourUTC int `json:"start_hour_utc"`
	}
	_ = json.NewDecoder(r.Body).Decode(&in)
	updated, err := s.Engine.UpdateNightWatch(r.Context(), p.ID, in.StartHourUTC)
	if err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, updated)
}

func (s *Server) handleWorldMap(w http.ResponseWriter, r *http.Request, p *store.Player) {
	season, _ := s.Engine.GetSeason(r.Context())
	tiles, err := s.Engine.GetWorldMap(r.Context())
	if err != nil {
		writeErr(w, http.StatusInternalServerError, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"season": season, "tiles": tiles})
}

func (s *Server) handleWorldCities(w http.ResponseWriter, r *http.Request, p *store.Player) {
	cities, err := s.Engine.ListAllCitiesSummary(r.Context())
	if err != nil {
		writeErr(w, http.StatusInternalServerError, err.Error())
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"cities": cities})
}

func (s *Server) handleChronicle(w http.ResponseWriter, r *http.Request, p *store.Player) {
	list, _ := s.Engine.ListChronicles(r.Context())
	writeJSON(w, http.StatusOK, map[string]any{"entries": list})
}

func (s *Server) handleKingList(w http.ResponseWriter, r *http.Request, p *store.Player) {
	rows, _ := s.Engine.GetKingList(r.Context())
	writeJSON(w, http.StatusOK, map[string]any{"king_list": rows})
}

func (s *Server) handleUpgrade(w http.ResponseWriter, r *http.Request, p *store.Player) {
	cityID := r.PathValue("cityId")
	var in struct {
		Building game.BuildingType `json:"building"`
	}
	_ = json.NewDecoder(r.Body).Decode(&in)
	ev, city, err := s.Engine.QueueBuildingUpgrade(r.Context(), p.ID, cityID, in.Building, "browser")
	if err != nil {
		writeActionErr(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"event": ev, "city": city})
}

func (s *Server) handleTrain(w http.ResponseWriter, r *http.Request, p *store.Player) {
	cityID := r.PathValue("cityId")
	var in struct {
		Unit  game.UnitType `json:"unit"`
		Count int           `json:"count"`
	}
	_ = json.NewDecoder(r.Body).Decode(&in)
	ev, city, err := s.Engine.QueueUnitTraining(r.Context(), p.ID, cityID, in.Unit, in.Count, "browser")
	if err != nil {
		writeActionErr(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"event": ev, "city": city})
}

func (s *Server) handleResearch(w http.ResponseWriter, r *http.Request, p *store.Player) {
	cityID := r.PathValue("cityId")
	var in struct {
		TechID game.TechID `json:"tech_id"`
	}
	_ = json.NewDecoder(r.Body).Decode(&in)
	ev, city, err := s.Engine.QueueTechResearch(r.Context(), p.ID, cityID, in.TechID, "browser")
	if err != nil {
		writeActionErr(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"event": ev, "city": city})
}

func (s *Server) handleHydrology(w http.ResponseWriter, r *http.Request, p *store.Player) {
	cityID := r.PathValue("cityId")
	var in struct {
		FarmingMode  game.FarmingMode `json:"farming_mode"`
		SluiceRaised *bool            `json:"sluice_raised"`
	}
	_ = json.NewDecoder(r.Body).Decode(&in)
	city, err := s.Engine.SetHydrologyPolicy(r.Context(), p.ID, cityID, in.FarmingMode, in.SluiceRaised, "browser")
	if err != nil {
		writeActionErr(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"city": city})
}

func (s *Server) handleTrade(w http.ResponseWriter, r *http.Request, p *store.Player) {
	cityID := r.PathValue("cityId")
	var in struct {
		Destination string  `json:"destination"`
		SilverSpend float64 `json:"silver_spend"`
	}
	_ = json.NewDecoder(r.Body).Decode(&in)
	ev, city, err := s.Engine.DispatchTradeBarge(r.Context(), p.ID, cityID, in.Destination, in.SilverSpend, "browser")
	if err != nil {
		writeActionErr(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"event": ev, "city": city})
}

func (s *Server) handleHeal(w http.ResponseWriter, r *http.Request, p *store.Player) {
	cityID := r.PathValue("cityId")
	city, err := s.Engine.HealWounded(r.Context(), p.ID, cityID, "browser")
	if err != nil {
		writeActionErr(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"city": city})
}

func (s *Server) handleDispatchArmy(w http.ResponseWriter, r *http.Request, p *store.Player) {
	var in struct {
		SourceCityID string          `json:"source_city_id"`
		TargetCityID string          `json:"target_city_id"`
		Units        game.UnitCounts `json:"units"`
		Mission      string          `json:"mission"`
	}
	_ = json.NewDecoder(r.Body).Decode(&in)
	if in.SourceCityID == "" {
		cities, _ := s.Engine.GetPlayerCities(r.Context(), p.ID)
		if len(cities) > 0 {
			in.SourceCityID = cities[0].ID
		}
	}
	ev, city, err := s.Engine.DispatchArmy(r.Context(), p.ID, in.SourceCityID, engine.DispatchArmyInput{
		TargetCityID: in.TargetCityID, Units: in.Units, Mission: in.Mission,
	}, "browser")
	if err != nil {
		writeActionErr(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"event": ev, "city": city})
}

func (s *Server) handleSimulateBattle(w http.ResponseWriter, r *http.Request, p *store.Player) {
	var in struct {
		SourceCityID string          `json:"source_city_id"`
		TargetCityID string          `json:"target_city_id"`
		Units        game.UnitCounts `json:"units"`
		IsRiver      bool            `json:"is_river"`
	}
	_ = json.NewDecoder(r.Body).Decode(&in)
	cities, _ := s.Engine.GetPlayerCities(r.Context(), p.ID)
	if len(cities) == 0 {
		writeErr(w, http.StatusNotFound, "no city")
		return
	}
	src := cities[0]
	dst, err := s.Engine.GetEvaluatedCity(r.Context(), in.TargetCityID)
	if err != nil {
		writeErr(w, http.StatusNotFound, "target city not found")
		return
	}
	now := s.Engine.Now()
	report := game.ResolveBattle(
		game.ArmyForce{OwnerID: src.PlayerID, OwnerName: src.OwnerName, CityName: src.Name, Deity: src.PatronDeity, Units: in.Units, Techs: src.Techs, HumanOrderedAt: &now},
		game.ArmyForce{OwnerID: dst.PlayerID, OwnerName: dst.OwnerName, CityName: dst.Name, Deity: dst.PatronDeity, Units: dst.Units, Techs: dst.Techs},
		game.BattleContext{
			SeasonID: store.DefaultSeasonID, EventID: "browser-sim", ExecAt: now,
			Terrain: game.TerrainPlain, WallLevel: dst.Buildings[game.BldgRampart],
			DefenderWallBonus: dst.Rates.WallDefenseBonus, DefenderWoundedRecovery: dst.Rates.WoundedRecovery,
			DefenderVaultFloor: dst.Rates.VaultFloor, DefenderResources: dst.Resources, IsRiverAssault: in.IsRiver,
		},
	)
	writeJSON(w, http.StatusOK, map[string]any{"report": report, "target_name": dst.Name})
}

func (s *Server) handleListBattles(w http.ResponseWriter, r *http.Request, p *store.Player) {
	list, _ := s.Engine.ListBattleReports(r.Context(), p.ID)
	writeJSON(w, http.StatusOK, map[string]any{"battles": list})
}

func (s *Server) handleListContracts(w http.ResponseWriter, r *http.Request, p *store.Player) {
	list, _ := s.Engine.ListClayContracts(r.Context(), p.ID)
	writeJSON(w, http.StatusOK, map[string]any{"contracts": list})
}

func (s *Server) handleProposeContract(w http.ResponseWriter, r *http.Request, p *store.Player) {
	var in struct {
		TargetPlayerID string `json:"target_player_id"`
		ContractType   string `json:"contract_type"`
		Terms          string `json:"terms"`
		DurationDays   int    `json:"duration_days"`
	}
	_ = json.NewDecoder(r.Body).Decode(&in)
	c, err := s.Engine.ProposeClayContract(r.Context(), p.ID, in.TargetPlayerID, in.ContractType, in.Terms, in.DurationDays)
	if err != nil {
		writeActionErr(w, err)
		return
	}
	writeJSON(w, http.StatusCreated, map[string]any{"contract": c})
}

func (s *Server) handleBreakContract(w http.ResponseWriter, r *http.Request, p *store.Player) {
	id := r.PathValue("contractId")
	if err := s.Engine.BreakClayContract(r.Context(), p.ID, id); err != nil {
		writeActionErr(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"status": "broken", "utu_disfavor_hours": 48})
}

func (s *Server) handleListPetitions(w http.ResponseWriter, r *http.Request, p *store.Player) {
	list, _ := s.Engine.ListPetitions(r.Context(), p.ID)
	writeJSON(w, http.StatusOK, map[string]any{"petitions": list})
}

func (s *Server) handleResolvePetition(w http.ResponseWriter, r *http.Request, p *store.Player) {
	pid := r.PathValue("petitionId")
	var in struct {
		ChoiceID string `json:"choice_id"`
	}
	_ = json.NewDecoder(r.Body).Decode(&in)
	res, err := s.Engine.ResolvePetition(r.Context(), p.ID, pid, in.ChoiceID)
	if err != nil {
		writeActionErr(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"petition": res})
}

func (s *Server) handleListSeals(w http.ResponseWriter, r *http.Request, p *store.Player) {
	seals, _ := s.MCP.ListSeals(r.Context(), p.ID)
	writeJSON(w, http.StatusOK, map[string]any{"seals": seals})
}

func (s *Server) handleMintSeal(w http.ResponseWriter, r *http.Request, p *store.Player) {
	var in mcp.MintSealInput
	_ = json.NewDecoder(r.Body).Decode(&in)
	seal, rawToken, err := s.MCP.MintSeal(r.Context(), p.ID, in)
	if err != nil {
		writeErr(w, http.StatusBadRequest, err.Error())
		return
	}
	writeJSON(w, http.StatusCreated, map[string]any{"seal": seal, "raw_token": rawToken})
}

func (s *Server) handleUpdateSeal(w http.ResponseWriter, r *http.Request, p *store.Player) {
	sealID := r.PathValue("sealId")
	var in struct {
		Tier           string   `json:"tier"`
		Scopes         []string `json:"scopes"`
		TradeSilverCap float64  `json:"trade_silver_cap"`
	}
	_ = json.NewDecoder(r.Body).Decode(&in)
	seal, err := s.MCP.UpdateSeal(r.Context(), p.ID, sealID, in.Tier, in.Scopes, in.TradeSilverCap)
	if err != nil {
		writeActionErr(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"seal": seal})
}

func (s *Server) handleRevokeSeal(w http.ResponseWriter, r *http.Request, p *store.Player) {
	sealID := r.PathValue("sealId")
	if err := s.MCP.RevokeSeal(r.Context(), p.ID, sealID); err != nil {
		writeActionErr(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"status": "revoked"})
}

func (s *Server) handleMCPAudit(w http.ResponseWriter, r *http.Request, p *store.Player) {
	entries, _ := s.MCP.ListAuditLog(r.Context(), p.ID)
	writeJSON(w, http.StatusOK, map[string]any{"audit": entries})
}

func writeActionErr(w http.ResponseWriter, err error) {
	switch {
	case errors.Is(err, engine.ErrNotFound):
		writeErr(w, http.StatusNotFound, err.Error())
	case errors.Is(err, engine.ErrInsufficientResources), errors.Is(err, engine.ErrInvalidAction):
		writeErr(w, http.StatusBadRequest, err.Error())
	default:
		writeErr(w, http.StatusInternalServerError, err.Error())
	}
}

func writeErr(w http.ResponseWriter, status int, msg string) {
	writeJSON(w, status, map[string]any{"error": msg})
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}
