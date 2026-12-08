package mcp

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"net/http"
	"slices"
	"strings"
	"time"

	"github.com/google/uuid"

	"github.com/yusufpapurcu/sumer-civilization/backend/internal/engine"
	"github.com/yusufpapurcu/sumer-civilization/backend/internal/game"
	"github.com/yusufpapurcu/sumer-civilization/backend/internal/store"
)

const (
	ScopeRead           = "sumer:read"
	ScopeEconUpkeep     = "sumer:econ:upkeep"
	ScopeTradeCapped    = "sumer:trade:capped"
	ScopeBuild          = "sumer:build"
	ScopeMilitaryDefend = "sumer:military:defend"
	ScopeScout          = "sumer:scout"
	ScopeMilitaryAttack = "sumer:military:attack"
	ScopeDiplomacy      = "sumer:diplomacy"
	ScopeDecrees        = "sumer:decrees"
)

var AllScopes = []string{
	ScopeRead, ScopeEconUpkeep, ScopeTradeCapped, ScopeBuild,
	ScopeMilitaryDefend, ScopeScout, ScopeMilitaryAttack, ScopeDiplomacy, ScopeDecrees,
}

var TierPresets = map[string][]string{
	"oracle": {ScopeRead},
	"royal_scribe": {
		ScopeRead, ScopeEconUpkeep, ScopeTradeCapped,
	},
	"war_minister": {
		ScopeRead, ScopeEconUpkeep, ScopeTradeCapped, ScopeBuild, ScopeMilitaryDefend, ScopeScout,
	},
	"sovereign_proxy": AllScopes,
}

type Server struct {
	Engine *engine.Engine
}

func NewServer(eng *engine.Engine) *Server {
	return &Server{Engine: eng}
}

// --- CYLINDER SEAL (TOKEN) MANAGEMENT ---

type MintSealInput struct {
	Label          string   `json:"label"`
	Tier           string   `json:"tier"`
	CustomScopes   []string `json:"scopes,omitempty"`
	TradeSilverCap float64  `json:"trade_silver_cap"`
}

func (s *Server) MintSeal(ctx context.Context, playerID string, in MintSealInput) (*store.MCPSeal, string, error) {
	if in.Tier == "" {
		in.Tier = "royal_scribe" // Default preset per v1.1 GDD
	}
	scopes := in.CustomScopes
	if len(scopes) == 0 {
		preset, ok := TierPresets[in.Tier]
		if !ok {
			preset = TierPresets["royal_scribe"]
			in.Tier = "royal_scribe"
		}
		scopes = append([]string(nil), preset...)
	}
	if !slices.Contains(scopes, ScopeRead) {
		scopes = append([]string{ScopeRead}, scopes...)
	}
	if in.Label == "" {
		in.Label = "Royal Sukkal Seal"
	}
	if in.TradeSilverCap <= 0 {
		in.TradeSilverCap = 250
	}

	rawBytes := make([]byte, 24)
	_, _ = rand.Read(rawBytes)
	rawToken := "sumer_seal_" + hex.EncodeToString(rawBytes)
	tokenHash := engine.HashToken(rawToken)
	preview := rawToken[:18] + "..." + rawToken[len(rawToken)-4:]

	seal := &store.MCPSeal{
		ID:             "seal-" + uuid.NewString()[:10],
		PlayerID:       playerID,
		Label:          in.Label,
		TokenPreview:   preview,
		Tier:           in.Tier,
		Scopes:         scopes,
		TradeSilverCap: in.TradeSilverCap,
		CreatedAt:      s.Engine.Now(),
	}
	scopesB, _ := json.Marshal(seal.Scopes)

	_, err := s.Engine.Store.DB.Exec(ctx, `
		INSERT INTO mcp_seals (id, player_id, label, token_hash, token_preview, tier, scopes_json, trade_silver_cap, created_at)
		VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9)`,
		seal.ID, seal.PlayerID, seal.Label, tokenHash, seal.TokenPreview, seal.Tier, scopesB, seal.TradeSilverCap, seal.CreatedAt,
	)
	if err != nil {
		return nil, "", err
	}
	return seal, rawToken, nil
}

func (s *Server) UpdateSeal(ctx context.Context, playerID, sealID, tier string, scopes []string, tradeCap float64) (*store.MCPSeal, error) {
	if len(scopes) == 0 && tier != "" {
		if preset, ok := TierPresets[tier]; ok {
			scopes = append([]string(nil), preset...)
		}
	}
	if !slices.Contains(scopes, ScopeRead) {
		scopes = append([]string{ScopeRead}, scopes...)
	}
	if tradeCap <= 0 {
		tradeCap = 250
	}
	scopesB, _ := json.Marshal(scopes)
	tag, err := s.Engine.Store.DB.Exec(ctx, `
		UPDATE mcp_seals SET tier = $1, scopes_json = $2, trade_silver_cap = $3
		WHERE id = $4 AND player_id = $5 AND revoked_at IS NULL`,
		tier, scopesB, tradeCap, sealID, playerID,
	)
	if err != nil || tag.RowsAffected() == 0 {
		return nil, engine.ErrNotFound
	}
	seals, err := s.ListSeals(ctx, playerID)
	if err != nil {
		return nil, err
	}
	for i := range seals {
		if seals[i].ID == sealID {
			return &seals[i], nil
		}
	}
	return nil, engine.ErrNotFound
}

func (s *Server) RevokeSeal(ctx context.Context, playerID, sealID string) error {
	now := s.Engine.Now()
	tag, err := s.Engine.Store.DB.Exec(ctx, `UPDATE mcp_seals SET revoked_at = $1 WHERE id = $2 AND player_id = $3`, now, sealID, playerID)
	if err != nil || tag.RowsAffected() == 0 {
		return engine.ErrNotFound
	}
	return nil
}

func (s *Server) ListSeals(ctx context.Context, playerID string) ([]store.MCPSeal, error) {
	rows, err := s.Engine.Store.DB.Query(ctx, `
		SELECT id, player_id, label, token_preview, tier, scopes_json, trade_silver_cap, revoked_at, created_at
		FROM mcp_seals WHERE player_id = $1 ORDER BY created_at DESC`, playerID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make([]store.MCPSeal, 0)
	for rows.Next() {
		var sl store.MCPSeal
		var sb []byte
		if err := rows.Scan(&sl.ID, &sl.PlayerID, &sl.Label, &sl.TokenPreview, &sl.Tier, &sb, &sl.TradeSilverCap, &sl.RevokedAt, &sl.CreatedAt); err == nil {
			_ = json.Unmarshal(sb, &sl.Scopes)
			out = append(out, sl)
		}
	}
	return out, nil
}

func (s *Server) ListAuditLog(ctx context.Context, playerID string) ([]store.MCPAuditEntry, error) {
	rows, err := s.Engine.Store.DB.Query(ctx, `
		SELECT id, player_id, seal_id, method, tool_name, args_json, outcome, detail, created_at
		FROM mcp_audit_log WHERE player_id = $1 ORDER BY created_at DESC LIMIT 60`, playerID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make([]store.MCPAuditEntry, 0)
	for rows.Next() {
		var a store.MCPAuditEntry
		if err := rows.Scan(&a.ID, &a.PlayerID, &a.SealID, &a.Method, &a.ToolName, &a.Args, &a.Outcome, &a.Detail, &a.CreatedAt); err == nil {
			out = append(out, a)
		}
	}
	return out, nil
}

func (s *Server) authenticateSeal(ctx context.Context, authHeader string) (*store.MCPSeal, error) {
	if !strings.HasPrefix(authHeader, "Bearer ") {
		return nil, engine.ErrUnauthorized
	}
	raw := strings.TrimSpace(strings.TrimPrefix(authHeader, "Bearer "))
	if raw == "" {
		return nil, engine.ErrUnauthorized
	}
	hash := engine.HashToken(raw)
	var sl store.MCPSeal
	var sb []byte
	err := s.Engine.Store.DB.QueryRow(ctx, `
		SELECT id, player_id, label, token_preview, tier, scopes_json, trade_silver_cap, revoked_at, created_at
		FROM mcp_seals WHERE token_hash = $1 AND revoked_at IS NULL`, hash).Scan(
		&sl.ID, &sl.PlayerID, &sl.Label, &sl.TokenPreview, &sl.Tier, &sb, &sl.TradeSilverCap, &sl.RevokedAt, &sl.CreatedAt,
	)
	if err != nil {
		return nil, engine.ErrUnauthorized
	}
	_ = json.Unmarshal(sb, &sl.Scopes)
	return &sl, nil
}

func (s *Server) logAudit(ctx context.Context, playerID, sealID, method, toolName string, args any, outcome, detail string) {
	b, _ := json.Marshal(args)
	if len(b) == 0 || string(b) == "null" {
		b = []byte("{}")
	}
	_, _ = s.Engine.Store.DB.Exec(ctx, `
		INSERT INTO mcp_audit_log (player_id, seal_id, method, tool_name, args_json, outcome, detail, created_at)
		VALUES ($1,$2,$3,$4,$5,$6,$7,$8)`,
		playerID, sealID, method, toolName, b, outcome, detail, s.Engine.Now(),
	)
	s.Engine.Store.PublishUpdate(ctx, map[string]any{
		"type": "mcp_audit", "player_id": playerID, "tool": toolName, "outcome": outcome, "detail": detail,
	})
}

// --- RFC 9728 OAUTH 2.1 PROTECTED RESOURCE METADATA ---

func (s *Server) HandleProtectedResourceMetadata(w http.ResponseWriter, r *http.Request) {
	scheme := "http"
	if r.TLS != nil {
		scheme = "https"
	}
	base := fmt.Sprintf("%s://%s", scheme, r.Host)
	writeJSON(w, http.StatusOK, map[string]any{
		"resource":                 base + "/v1/mcp",
		"authorization_servers":    []string{base},
		"scopes_supported":         AllScopes,
		"bearer_methods_supported": []string{"header"},
		"sumer_throne_lease_hours": int(engine.HumanPresenceLeaseDuration.Hours()),
	})
}

// --- STREAMABLE HTTP MCP ENDPOINT (POST JSON-RPC + GET SSE) ---

type rpcRequest struct {
	JSONRPC string          `json:"jsonrpc"`
	ID      any             `json:"id"`
	Method  string          `json:"method"`
	Params  json.RawMessage `json:"params,omitempty"`
}

type rpcError struct {
	Code    int    `json:"code"`
	Message string `json:"message"`
	Data    any    `json:"data,omitempty"`
}

type rpcResponse struct {
	JSONRPC string    `json:"jsonrpc"`
	ID      any       `json:"id"`
	Result  any       `json:"result,omitempty"`
	Error   *rpcError `json:"error,omitempty"`
}

func (s *Server) HandleMCP(w http.ResponseWriter, r *http.Request) {
	ctx := r.Context()

	seal, err := s.authenticateSeal(ctx, r.Header.Get("Authorization"))
	if err != nil {
		w.Header().Set("WWW-Authenticate", `Bearer resource_metadata="/.well-known/oauth-protected-resource"`)
		writeJSON(w, http.StatusUnauthorized, rpcResponse{
			JSONRPC: "2.0",
			Error:   &rpcError{Code: -32000, Message: "INVALID_OR_REVOKED_CYLINDER_SEAL"},
		})
		return
	}

	// RUTHLESS 7-DAY HUMAN PRESENCE TETHER CHECK (enforced on EVERY MCP request!)
	lease, err := s.Engine.GetLeaseStatus(ctx, seal.PlayerID)
	if err != nil || !lease.Active {
		s.logAudit(ctx, seal.PlayerID, seal.ID, r.Method, "", nil, "blocked_silent_throne", "7-day human browser presence lease expired")
		writeJSON(w, http.StatusForbidden, rpcResponse{
			JSONRPC: "2.0",
			Error: &rpcError{
				Code:    -32001,
				Message: "THRONE_SILENT_LEASE_EXPIRED",
				Data: map[string]any{
					"reason":          "The human ruler has not logged into the browser Throne Room within 168 hours (7 days). All MCP Cylinder Seal access is severed until the ruler sits on the throne.",
					"last_checkin_at": lease.LastCheckinAt,
					"expired_at":      lease.ExpiresAt,
				},
			},
		})
		return
	}

	// Streamable HTTP SSE stream for push alerts (raids, lease warnings, world omens)
	if r.Method == http.MethodGet {
		s.handleMCPSSE(w, r, seal, lease)
		return
	}
	if r.Method != http.MethodPost {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}

	var req rpcRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSON(w, http.StatusBadRequest, rpcResponse{
			JSONRPC: "2.0",
			Error:   &rpcError{Code: -32700, Message: "parse error"},
		})
		return
	}

	// Scribe Ink Rate Limit (120 reads/min, 20 writes/hr)
	isWrite := req.Method == "tools/call" && !strings.Contains(string(req.Params), `"simulate_battle"`)
	if ok := s.checkRateLimit(ctx, seal.PlayerID, isWrite); !ok {
		s.logAudit(ctx, seal.PlayerID, seal.ID, req.Method, "", nil, "rate_limited", "Scribe Ink hourly quota exceeded")
		writeJSON(w, http.StatusTooManyRequests, rpcResponse{
			JSONRPC: "2.0", ID: req.ID,
			Error: &rpcError{Code: -32002, Message: "SCRIBE_INK_QUOTA_EXCEEDED"},
		})
		return
	}

	switch req.Method {
	case "initialize":
		writeJSON(w, http.StatusOK, rpcResponse{
			JSONRPC: "2.0", ID: req.ID,
			Result: map[string]any{
				"protocolVersion": "2025-03-26",
				"capabilities": map[string]any{
					"resources": map[string]any{"subscribe": true},
					"tools":     map[string]any{},
				},
				"serverInfo": map[string]any{
					"name":    "sumer-sukkal-mcp",
					"version": "1.1.0",
				},
				"throneLease": lease,
			},
		})

	case "resources/list":
		writeJSON(w, http.StatusOK, rpcResponse{
			JSONRPC: "2.0", ID: req.ID,
			Result: map[string]any{"resources": resourceDefinitions()},
		})

	case "resources/read":
		var params struct {
			URI string `json:"uri"`
		}
		_ = json.Unmarshal(req.Params, &params)
		data, err := s.readResource(ctx, seal, lease, params.URI)
		if err != nil {
			writeJSON(w, http.StatusBadRequest, rpcResponse{JSONRPC: "2.0", ID: req.ID, Error: &rpcError{Code: -32602, Message: err.Error()}})
			return
		}
		s.logAudit(ctx, seal.PlayerID, seal.ID, "resources/read", params.URI, nil, "ok", "read resource")
		textBytes, _ := json.MarshalIndent(data, "", "  ")
		writeJSON(w, http.StatusOK, rpcResponse{
			JSONRPC: "2.0", ID: req.ID,
			Result: map[string]any{
				"contents": []map[string]any{{
					"uri":      params.URI,
					"mimeType": "application/json",
					"text":     string(textBytes),
				}},
			},
		})

	case "tools/list":
		writeJSON(w, http.StatusOK, rpcResponse{
			JSONRPC: "2.0", ID: req.ID,
			Result: map[string]any{"tools": toolDefinitions()},
		})

	case "tools/call":
		var params struct {
			Name      string          `json:"name"`
			Arguments json.RawMessage `json:"arguments"`
		}
		_ = json.Unmarshal(req.Params, &params)
		s.handleToolCall(w, ctx, req.ID, seal, params.Name, params.Arguments)

	default:
		writeJSON(w, http.StatusOK, rpcResponse{
			JSONRPC: "2.0", ID: req.ID,
			Error: &rpcError{Code: -32601, Message: "method not found"},
		})
	}
}

func (s *Server) handleMCPSSE(w http.ResponseWriter, r *http.Request, seal *store.MCPSeal, lease *engine.LeaseStatus) {
	flusher, ok := w.(http.Flusher)
	if !ok {
		http.Error(w, "streaming unsupported", http.StatusInternalServerError)
		return
	}
	w.Header().Set("Content-Type", "text/event-stream")
	w.Header().Set("Cache-Control", "no-cache")
	w.Header().Set("Connection", "keep-alive")

	// Send initial lease & warning frame immediately
	initEvt, _ := json.Marshal(map[string]any{
		"type":  "throne.lease.status",
		"lease": lease,
		"seal":  seal.Tier,
	})
	fmt.Fprintf(w, "event: sumer\ndata: %s\n\n", initEvt)
	flusher.Flush()

	sub := s.Engine.Store.Redis.Subscribe(r.Context(), store.PubSubChannel)
	defer sub.Close()
	ch := sub.Channel()

	ping := time.NewTicker(20 * time.Second)
	defer ping.Stop()

	for {
		select {
		case <-r.Context().Done():
			return
		case <-ping.C:
			fmt.Fprintf(w, ": keepalive\n\n")
			flusher.Flush()
		case msg := <-ch:
			fmt.Fprintf(w, "event: sumer\ndata: %s\n\n", msg.Payload)
			flusher.Flush()
		}
	}
}

func (s *Server) readResource(ctx context.Context, seal *store.MCPSeal, lease *engine.LeaseStatus, uri string) (any, error) {
	switch uri {
	case "sumer://empire/overview":
		player, err := s.Engine.GetPlayer(ctx, seal.PlayerID)
		if err != nil {
			return nil, err
		}
		cities, _ := s.Engine.GetPlayerCities(ctx, seal.PlayerID)
		events, _ := s.Engine.ListPendingEvents(ctx, seal.PlayerID)
		season, _ := s.Engine.GetSeason(ctx)
		return map[string]any{"season": season, "player": player, "cities": cities, "pending_events": events}, nil
	case "sumer://throne/lease":
		return map[string]any{"lease": lease, "seal": seal}, nil
	case "sumer://map/basin":
		cities, _ := s.Engine.ListAllCitiesSummary(ctx)
		season, _ := s.Engine.GetSeason(ctx)
		return map[string]any{"season": season, "cities": cities}, nil
	case "sumer://chronicle/battles":
		return s.Engine.ListBattleReports(ctx, seal.PlayerID)
	case "sumer://diplomacy/contracts":
		return s.Engine.ListClayContracts(ctx, seal.PlayerID)
	default:
		return nil, fmt.Errorf("unknown resource URI: %s", uri)
	}
}

func requiredScopeForTool(name string) (string, bool) {
	m := map[string]string{
		"simulate_battle":            ScopeRead,
		"maintain_canals_and_fallow": ScopeEconUpkeep,
		"heal_wounded":               ScopeEconUpkeep,
		"dispatch_trade_barge":       ScopeTradeCapped,
		"queue_construction":         ScopeBuild,
		"research_tablet":            ScopeBuild,
		"train_units":                ScopeMilitaryDefend,
		"dispatch_army":              ScopeMilitaryAttack,
		"propose_clay_contract":      ScopeDiplomacy,
	}
	sc, ok := m[name]
	return sc, ok
}

func (s *Server) handleToolCall(w http.ResponseWriter, ctx context.Context, id any, seal *store.MCPSeal, toolName string, rawArgs json.RawMessage) {
	reqScope, ok := requiredScopeForTool(toolName)
	if !ok {
		writeJSON(w, http.StatusOK, rpcResponse{JSONRPC: "2.0", ID: id, Error: &rpcError{Code: -32602, Message: "unknown tool: " + toolName}})
		return
	}
	if !slices.Contains(seal.Scopes, reqScope) {
		s.logAudit(ctx, seal.PlayerID, seal.ID, "tools/call", toolName, rawArgs, "blocked_scope", "requires scope "+reqScope)
		w.Header().Set("WWW-Authenticate", fmt.Sprintf(`Bearer error="insufficient_scope", scope="%s"`, reqScope))
		writeJSON(w, http.StatusForbidden, rpcResponse{
			JSONRPC: "2.0", ID: id,
			Error: &rpcError{
				Code:    -32003,
				Message: "INSUFFICIENT_SCOPE",
				Data: map[string]any{
					"required_scope": reqScope,
					"current_tier":   seal.Tier,
					"current_scopes": seal.Scopes,
				},
			},
		})
		return
	}

	cities, err := s.Engine.GetPlayerCities(ctx, seal.PlayerID)
	if err != nil || len(cities) == 0 {
		writeJSON(w, http.StatusOK, rpcResponse{JSONRPC: "2.0", ID: id, Error: &rpcError{Code: -32004, Message: "no city found for player"}})
		return
	}
	defaultCityID := cities[0].ID

	var result any
	var detail string

	switch toolName {
	case "simulate_battle":
		var a struct {
			TargetCityID string          `json:"target_city_id"`
			Units        game.UnitCounts `json:"units"`
			IsRiver      bool            `json:"is_river"`
		}
		_ = json.Unmarshal(rawArgs, &a)
		dst, err2 := s.Engine.GetEvaluatedCity(ctx, a.TargetCityID)
		if err2 != nil {
			err = err2
		} else {
			src := cities[0]
			report := game.ResolveBattle(
				game.ArmyForce{OwnerID: src.PlayerID, CityName: src.Name, Deity: src.PatronDeity, Units: a.Units, Techs: src.Techs},
				game.ArmyForce{OwnerID: dst.PlayerID, CityName: dst.Name, Deity: dst.PatronDeity, Units: dst.Units, Techs: dst.Techs},
				game.BattleContext{
					SeasonID: store.DefaultSeasonID, EventID: "sim", ExecAt: s.Engine.Now(),
					Terrain: game.TerrainPlain, WallLevel: dst.Buildings[game.BldgRampart],
					DefenderWallBonus: dst.Rates.WallDefenseBonus, DefenderWoundedRecovery: dst.Rates.WoundedRecovery,
					DefenderVaultFloor: dst.Rates.VaultFloor, DefenderResources: dst.Resources, IsRiverAssault: a.IsRiver,
				},
			)
			result = report
			detail = fmt.Sprintf("simulated vs %s -> winner=%s ratio=%.2f", dst.Name, report.Winner, report.PowerRatio)
		}

	case "maintain_canals_and_fallow":
		var a struct {
			CityID       string           `json:"city_id"`
			FarmingMode  game.FarmingMode `json:"farming_mode"`
			SluiceRaised *bool            `json:"sluice_raised"`
		}
		_ = json.Unmarshal(rawArgs, &a)
		cid := a.CityID
		if cid == "" {
			cid = defaultCityID
		}
		var updated *store.City
		updated, err = s.Engine.SetHydrologyPolicy(ctx, seal.PlayerID, cid, a.FarmingMode, a.SluiceRaised, "mcp")
		result = updated
		detail = fmt.Sprintf("set farming_mode=%s", a.FarmingMode)

	case "heal_wounded":
		var a struct{ CityID string `json:"city_id"` }
		_ = json.Unmarshal(rawArgs, &a)
		cid := a.CityID
		if cid == "" {
			cid = defaultCityID
		}
		result, err = s.Engine.HealWounded(ctx, seal.PlayerID, cid, "mcp")
		detail = "healed wounded in Temple Infirmary"

	case "dispatch_trade_barge":
		var a struct {
			CityID      string  `json:"city_id"`
			Destination string  `json:"destination"`
			SilverSpend float64 `json:"silver_spend"`
		}
		_ = json.Unmarshal(rawArgs, &a)
		cid := a.CityID
		if cid == "" {
			cid = defaultCityID
		}
		if seal.Tier != "sovereign_proxy" && a.SilverSpend > seal.TradeSilverCap {
			err = fmt.Errorf("silver_spend %.0f exceeds Seal trade cap of %.0f Silver", a.SilverSpend, seal.TradeSilverCap)
		} else {
			var ev *store.ScheduledEvent
			ev, _, err = s.Engine.DispatchTradeBarge(ctx, seal.PlayerID, cid, a.Destination, a.SilverSpend, "mcp")
			result = ev
			detail = fmt.Sprintf("dispatched barge to %s (%.0f Silver)", a.Destination, a.SilverSpend)
		}

	case "queue_construction":
		var a struct {
			CityID   string            `json:"city_id"`
			Building game.BuildingType `json:"building"`
		}
		_ = json.Unmarshal(rawArgs, &a)
		cid := a.CityID
		if cid == "" {
			cid = defaultCityID
		}
		var ev *store.ScheduledEvent
		ev, _, err = s.Engine.QueueBuildingUpgrade(ctx, seal.PlayerID, cid, a.Building, "mcp")
		result = ev
		detail = fmt.Sprintf("queued %s upgrade", a.Building)

	case "research_tablet":
		var a struct {
			CityID string      `json:"city_id"`
			TechID game.TechID `json:"tech_id"`
		}
		_ = json.Unmarshal(rawArgs, &a)
		cid := a.CityID
		if cid == "" {
			cid = defaultCityID
		}
		var ev *store.ScheduledEvent
		ev, _, err = s.Engine.QueueTechResearch(ctx, seal.PlayerID, cid, a.TechID, "mcp")
		result = ev
		detail = fmt.Sprintf("queued tablet %s", a.TechID)

	case "train_units":
		var a struct {
			CityID string        `json:"city_id"`
			Unit   game.UnitType `json:"unit"`
			Count  int           `json:"count"`
		}
		_ = json.Unmarshal(rawArgs, &a)
		cid := a.CityID
		if cid == "" {
			cid = defaultCityID
		}
		var ev *store.ScheduledEvent
		ev, _, err = s.Engine.QueueUnitTraining(ctx, seal.PlayerID, cid, a.Unit, a.Count, "mcp")
		result = ev
		detail = fmt.Sprintf("trained %d %s", a.Count, a.Unit)

	case "dispatch_army":
		var a struct {
			CityID       string          `json:"city_id"`
			TargetCityID string          `json:"target_city_id"`
			Units        game.UnitCounts `json:"units"`
			Mission      string          `json:"mission"`
		}
		_ = json.Unmarshal(rawArgs, &a)
		cid := a.CityID
		if cid == "" {
			cid = defaultCityID
		}
		var ev *store.ScheduledEvent
		ev, _, err = s.Engine.DispatchArmy(ctx, seal.PlayerID, cid, engine.DispatchArmyInput{
			TargetCityID: a.TargetCityID, Units: a.Units, Mission: a.Mission,
		}, "mcp")
		result = ev
		detail = fmt.Sprintf("dispatched %d troops to %s", a.Units.Total(), a.TargetCityID)

	case "propose_clay_contract":
		var a struct {
			TargetPlayerID string `json:"target_player_id"`
			ContractType   string `json:"contract_type"`
			Terms          string `json:"terms"`
			DurationDays   int    `json:"duration_days"`
		}
		_ = json.Unmarshal(rawArgs, &a)
		result, err = s.Engine.ProposeClayContract(ctx, seal.PlayerID, a.TargetPlayerID, a.ContractType, a.Terms, a.DurationDays)
		detail = fmt.Sprintf("sealed %s contract with %s", a.ContractType, a.TargetPlayerID)
	}

	if err != nil {
		s.logAudit(ctx, seal.PlayerID, seal.ID, "tools/call", toolName, rawArgs, "error", err.Error())
		writeJSON(w, http.StatusOK, rpcResponse{
			JSONRPC: "2.0", ID: id,
			Result: map[string]any{
				"isError": true,
				"content": []map[string]any{{"type": "text", "text": err.Error()}},
			},
		})
		return
	}

	s.logAudit(ctx, seal.PlayerID, seal.ID, "tools/call", toolName, rawArgs, "ok", detail)
	outB, _ := json.MarshalIndent(result, "", "  ")
	writeJSON(w, http.StatusOK, rpcResponse{
		JSONRPC: "2.0", ID: id,
		Result: map[string]any{
			"content": []map[string]any{{"type": "text", "text": string(outB)}},
		},
	})
}

func (s *Server) checkRateLimit(ctx context.Context, playerID string, isWrite bool) bool {
	if !isWrite {
		key := fmt.Sprintf("rl:mcp:read:%s:%d", playerID, s.Engine.Now().Unix()/60)
		n, _ := s.Engine.Store.Redis.Incr(ctx, key).Result()
		if n == 1 {
			_ = s.Engine.Store.Redis.Expire(ctx, key, 2*time.Minute).Err()
		}
		return n <= 120
	}
	key := fmt.Sprintf("rl:mcp:write:%s:%d", playerID, s.Engine.Now().Unix()/3600)
	n, _ := s.Engine.Store.Redis.Incr(ctx, key).Result()
	if n == 1 {
		_ = s.Engine.Store.Redis.Expire(ctx, key, 2*time.Hour).Err()
	}
	return n <= 30
}

func resourceDefinitions() []map[string]any {
	return []map[string]any{
		{"uri": "sumer://empire/overview", "name": "Empire Overview", "description": "Cities, resources, rates, salinity, and queues.", "mimeType": "application/json"},
		{"uri": "sumer://throne/lease", "name": "7-Day Throne Lease", "description": "Hours remaining before human presence cutoff and Seal permissions.", "mimeType": "application/json"},
		{"uri": "sumer://map/basin", "name": "Two-Rivers Basin Summary", "description": "All visible city-states and season status.", "mimeType": "application/json"},
		{"uri": "sumer://chronicle/battles", "name": "Stele Battle Chronicles", "description": "Detailed deterministic battle reports.", "mimeType": "application/json"},
		{"uri": "sumer://diplomacy/contracts", "name": "Clay Contracts", "description": "Active and broken diplomatic tablets.", "mimeType": "application/json"},
	}
}

func toolDefinitions() []map[string]any {
	return []map[string]any{
		{"name": "simulate_battle", "description": "Simulate deterministic 4-phase combat against a target city (requires sumer:read).", "inputSchema": map[string]any{"type": "object", "properties": map[string]any{"target_city_id": map[string]any{"type": "string"}, "units": map[string]any{"type": "object"}, "is_river": map[string]any{"type": "boolean"}}, "required": []string{"target_city_id", "units"}}},
		{"name": "maintain_canals_and_fallow", "description": "Adjust farming mode (intensive|balanced|fallow_flush) or sluice gate (requires sumer:econ:upkeep).", "inputSchema": map[string]any{"type": "object", "properties": map[string]any{"city_id": map[string]any{"type": "string"}, "farming_mode": map[string]any{"type": "string"}, "sluice_raised": map[string]any{"type": "boolean"}}}},
		{"name": "heal_wounded", "description": "Heal wounded troops in Temple Infirmary (requires sumer:econ:upkeep).", "inputSchema": map[string]any{"type": "object", "properties": map[string]any{"city_id": map[string]any{"type": "string"}}}},
		{"name": "dispatch_trade_barge", "description": "Send Silver barge to dilmun, elam, or cedar within Seal silver cap (requires sumer:trade:capped).", "inputSchema": map[string]any{"type": "object", "properties": map[string]any{"city_id": map[string]any{"type": "string"}, "destination": map[string]any{"type": "string"}, "silver_spend": map[string]any{"type": "number"}}, "required": []string{"destination", "silver_spend"}}},
		{"name": "queue_construction", "description": "Upgrade a city building (requires sumer:build).", "inputSchema": map[string]any{"type": "object", "properties": map[string]any{"city_id": map[string]any{"type": "string"}, "building": map[string]any{"type": "string"}}, "required": []string{"building"}}},
		{"name": "research_tablet", "description": "Inscribe a Cuneiform technology tablet (requires sumer:build).", "inputSchema": map[string]any{"type": "object", "properties": map[string]any{"city_id": map[string]any{"type": "string"}, "tech_id": map[string]any{"type": "string"}}, "required": []string{"tech_id"}}},
		{"name": "train_units", "description": "Train military units (requires sumer:military:defend).", "inputSchema": map[string]any{"type": "object", "properties": map[string]any{"city_id": map[string]any{"type": "string"}, "unit": map[string]any{"type": "string"}, "count": map[string]any{"type": "integer"}}, "required": []string{"unit", "count"}}},
		{"name": "dispatch_army", "description": "Launch offensive raid, siege, or river assault (requires sumer:military:attack).", "inputSchema": map[string]any{"type": "object", "properties": map[string]any{"city_id": map[string]any{"type": "string"}, "target_city_id": map[string]any{"type": "string"}, "units": map[string]any{"type": "object"}, "mission": map[string]any{"type": "string"}}, "required": []string{"target_city_id", "units"}}},
		{"name": "propose_clay_contract", "description": "Seal a binding Clay Contract with another city-state (requires sumer:diplomacy).", "inputSchema": map[string]any{"type": "object", "properties": map[string]any{"target_player_id": map[string]any{"type": "string"}, "contract_type": map[string]any{"type": "string"}, "terms": map[string]any{"type": "string"}, "duration_days": map[string]any{"type": "integer"}}, "required": []string{"target_player_id", "contract_type", "terms"}}},
	}
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}
