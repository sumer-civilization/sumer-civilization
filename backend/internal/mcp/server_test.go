package mcp_test

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/yusufpapurcu/sumer-civilization/backend/internal/api"
	"github.com/yusufpapurcu/sumer-civilization/backend/internal/engine"
	"github.com/yusufpapurcu/sumer-civilization/backend/internal/game"
	"github.com/yusufpapurcu/sumer-civilization/backend/internal/mcp"
	"github.com/yusufpapurcu/sumer-civilization/backend/internal/store"
)

func TestMCPSukkalPermissionsAndSevenDayCutoff(t *testing.T) {
	dbURL := os.Getenv("DATABASE_URL")
	if dbURL == "" {
		dbURL = "postgres://sumer:sumer_dev_password@127.0.0.1:5432/sumer?sslmode=disable"
	}
	redisURL := os.Getenv("REDIS_URL")
	if redisURL == "" {
		redisURL = "redis://127.0.0.1:6379/0"
	}

	ctx := context.Background()
	st, err := store.New(ctx, dbURL, redisURL)
	if err != nil {
		t.Fatalf("connect store: %v", err)
	}
	defer st.Close()

	virtualNow := time.Now().UTC()
	eng := engine.New(st)
	eng.NowFn = func() time.Time { return virtualNow }

	mcpSrv := mcp.NewServer(eng)
	apiSrv := api.NewServer(eng, mcpSrv, "*")
	ts := httptest.NewServer(apiSrv.Handler())
	defer ts.Close()

	// 1. Register a fresh ruler
	uname := "lugal_" + uuid.NewString()[:8]
	player, city, _, err := eng.RegisterPlayer(ctx, engine.RegisterInput{
		Username:           uname,
		Password:           "bronze1234",
		DisplayName:        "Lugal Test",
		CityName:           "Test-Uruk",
		PatronDeity:        game.DeityEnki,
		NightWatchStartUTC: 22,
	})
	if err != nil {
		t.Fatalf("register player: %v", err)
	}
	if city.ID == "" {
		t.Fatal("expected capital city to be created")
	}

	// 2. Mint default Royal Scribe seal
	seal, rawToken, err := mcpSrv.MintSeal(ctx, player.ID, mcp.MintSealInput{Label: "Claude Vizier"})
	if err != nil {
		t.Fatalf("mint seal: %v", err)
	}
	if seal.Tier != "royal_scribe" {
		t.Fatalf("expected default tier royal_scribe, got %s", seal.Tier)
	}

	callMCP := func(method string, params any) (*http.Response, map[string]any) {
		body, _ := json.Marshal(map[string]any{
			"jsonrpc": "2.0",
			"id":      1,
			"method":  method,
			"params":  params,
		})
		req, _ := http.NewRequest(http.MethodPost, ts.URL+"/v1/mcp", bytes.NewReader(body))
		req.Header.Set("Authorization", "Bearer "+rawToken)
		req.Header.Set("Content-Type", "application/json")
		resp, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatalf("mcp request failed: %v", err)
		}
		defer resp.Body.Close()
		var parsed map[string]any
		_ = json.NewDecoder(resp.Body).Decode(&parsed)
		return resp, parsed
	}

	// 3. Royal Scribe can read resources and run routine upkeep
	resp, body := callMCP("resources/read", map[string]any{"uri": "sumer://empire/overview"})
	if resp.StatusCode != http.StatusOK || body["error"] != nil {
		t.Fatalf("expected 200 on empire overview, got status=%d body=%v", resp.StatusCode, body)
	}

	resp, body = callMCP("tools/call", map[string]any{
		"name":      "maintain_canals_and_fallow",
		"arguments": map[string]any{"farming_mode": "fallow_flush"},
	})
	if resp.StatusCode != http.StatusOK || body["error"] != nil {
		t.Fatalf("expected Royal Scribe to run maintain_canals_and_fallow, got %d %v", resp.StatusCode, body)
	}

	// 4. Royal Scribe is BLOCKED from offensive war dispatch (insufficient scope)
	resp, body = callMCP("tools/call", map[string]any{
		"name": "dispatch_army",
		"arguments": map[string]any{
			"target_city_id": "city-npc-1",
			"units":          map[string]int{"levy": 5},
			"mission":        "raid",
		},
	})
	if resp.StatusCode != http.StatusForbidden {
		t.Fatalf("expected 403 INSUFFICIENT_SCOPE for Royal Scribe dispatch_army, got %d %v", resp.StatusCode, body)
	}
	if !strings.Contains(resp.Header.Get("WWW-Authenticate"), "insufficient_scope") {
		t.Fatalf("expected WWW-Authenticate insufficient_scope header, got %q", resp.Header.Get("WWW-Authenticate"))
	}

	// 5. Escalate Seal to Sovereign Proxy (full access) -> dispatch_army succeeds & resolves battle
	_, err = mcpSrv.UpdateSeal(ctx, player.ID, seal.ID, "sovereign_proxy", nil, 1000)
	if err != nil {
		t.Fatalf("upgrade seal: %v", err)
	}
	resp, body = callMCP("tools/call", map[string]any{
		"name": "dispatch_army",
		"arguments": map[string]any{
			"target_city_id": "city-npc-1",
			"units":          map[string]int{"levy": 10, "phalanx": 5},
			"mission":        "raid",
		},
	})
	if resp.StatusCode != http.StatusOK || body["error"] != nil {
		t.Fatalf("expected Sovereign Proxy dispatch_army to succeed, got %d %v", resp.StatusCode, body)
	}

	// Advance clock by 5 minutes and process Redis ZSET event queue -> battle resolves!
	virtualNow = virtualNow.Add(5 * time.Minute)
	processed := eng.ProcessDueEvents(ctx)
	if processed == 0 {
		t.Fatal("expected due ARMY_ARRIVE event to be processed")
	}
	battles, _ := eng.ListBattleReports(ctx, player.ID)
	if len(battles) == 0 {
		t.Fatal("expected a battle report after ARMY_ARRIVE processed")
	}
	if battles[0].Report.AttackerLugalsGaze {
		t.Fatal("MCP-dispatched army should NOT receive Lugal's Gaze human morale bonus")
	}

	// 6. RUTHLESS 7-DAY CUTOFF: Advance clock 169 hours without browser check-in -> 403 THRONE_SILENT_LEASE_EXPIRED
	virtualNow = virtualNow.Add(169 * time.Hour)
	resp, body = callMCP("resources/read", map[string]any{"uri": "sumer://empire/overview"})
	if resp.StatusCode != http.StatusForbidden {
		t.Fatalf("expected 403 THRONE_SILENT_LEASE_EXPIRED after 7+ days, got %d %v", resp.StatusCode, body)
	}
	errMap, _ := body["error"].(map[string]any)
	if errMap["message"] != "THRONE_SILENT_LEASE_EXPIRED" {
		t.Fatalf("expected THRONE_SILENT_LEASE_EXPIRED error message, got %v", errMap)
	}

	// 7. Human returns to browser and Stamps the Clay Seal -> MCP access immediately restored!
	if _, err := eng.HumanThroneCheckin(ctx, player.ID); err != nil {
		t.Fatalf("throne checkin: %v", err)
	}
	resp, body = callMCP("resources/read", map[string]any{"uri": "sumer://throne/lease"})
	if resp.StatusCode != http.StatusOK || body["error"] != nil {
		t.Fatalf("expected MCP restored after browser Throne check-in, got %d %v", resp.StatusCode, body)
	}

	// 8. Verify Scribe Audit Ledger recorded every action including blocked ones
	audit, err := mcpSrv.ListAuditLog(ctx, player.ID)
	if err != nil || len(audit) < 5 {
		t.Fatalf("expected at least 5 audit ledger entries, got %d (err=%v)", len(audit), err)
	}
}
