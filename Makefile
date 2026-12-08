.PHONY: infra up down dev-backend dev-frontend test test-backend test-frontend verify-visual

infra:
	docker compose up -d postgres redis

up:
	docker compose up --build

down:
	docker compose down

dev-backend:
	cd backend && DATABASE_URL="postgres://sumer:sumer_dev_password@127.0.0.1:5432/sumer?sslmode=disable" REDIS_URL="redis://127.0.0.1:6379/0" go run ./cmd/server

dev-frontend:
	cd frontend && npm run dev

test-backend:
	cd backend && DATABASE_URL="postgres://sumer:sumer_dev_password@127.0.0.1:5432/sumer?sslmode=disable" REDIS_URL="redis://127.0.0.1:6379/0" go test -v -race ./...

test-frontend:
	cd frontend && npm run build

test: test-backend test-frontend

verify-visual:
	cd frontend && node scripts/verify-visual.mjs
