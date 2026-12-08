FROM golang:1.26-alpine AS builder
WORKDIR /app
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 GOOS=linux go build -o /sumer-server ./cmd/server

FROM alpine:3.21
RUN apk add --no-cache ca-certificates
COPY --from=builder /sumer-server /usr/local/bin/sumer-server
EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/sumer-server"]
