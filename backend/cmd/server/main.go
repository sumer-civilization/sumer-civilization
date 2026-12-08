package main

import (
	"context"
	"log"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/yusufpapurcu/sumer-civilization/backend/internal/api"
	"github.com/yusufpapurcu/sumer-civilization/backend/internal/engine"
	"github.com/yusufpapurcu/sumer-civilization/backend/internal/mcp"
	"github.com/yusufpapurcu/sumer-civilization/backend/internal/store"
)

func main() {
	ctx, cancel := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer cancel()

	port := envOr("PORT", "8080")
	dbURL := envOr("DATABASE_URL", "postgres://sumer:sumer_dev_password@127.0.0.1:5432/sumer?sslmode=disable")
	redisURL := envOr("REDIS_URL", "redis://127.0.0.1:6379/0")
	corsOrigin := envOr("CORS_ORIGIN", "http://localhost:5173")

	st, err := store.New(ctx, dbURL, redisURL)
	if err != nil {
		log.Fatalf("store init failed: %v", err)
	}
	defer st.Close()

	eng := engine.New(st)
	go eng.StartWorker(ctx)

	mcpSrv := mcp.NewServer(eng)
	apiSrv := api.NewServer(eng, mcpSrv, corsOrigin)
	go apiSrv.StartPubSubFanout(ctx)

	httpSrv := &http.Server{
		Addr:              ":" + port,
		Handler:           apiSrv.Handler(),
		ReadHeaderTimeout: 10 * time.Second,
	}

	go func() {
		log.Printf("SUMER: River of Decrees server listening on :%s (REST + WS + MCP /v1/mcp)", port)
		if err := httpSrv.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			log.Fatalf("http server error: %v", err)
		}
	}()

	<-ctx.Done()
	shutCtx, shutCancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer shutCancel()
	_ = httpSrv.Shutdown(shutCtx)
}

func envOr(k, def string) string {
	if v := os.Getenv(k); v != "" {
		return v
	}
	return def
}
