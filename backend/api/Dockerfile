# Build from the backend/api directory.
FROM golang:1.23-alpine AS build
WORKDIR /src

COPY go.mod ./
COPY go.sum* ./
RUN go mod download

COPY . .
RUN CGO_ENABLED=0 GOOS=linux go build -trimpath -ldflags="-s -w" -o /out/hlang-api ./cmd/api

FROM alpine:3.21
RUN addgroup -S hlang && adduser -S -G hlang hlang \
    && apk add --no-cache ca-certificates
WORKDIR /app
COPY --from=build /out/hlang-api /app/hlang-api
USER hlang
EXPOSE 8080
ENTRYPOINT ["/app/hlang-api"]
