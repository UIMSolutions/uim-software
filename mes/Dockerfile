# Manufacturing Execution System - backend (D / vibe.d) serving the Fiori 3 frontend and the /ui web UI.
# Build from the project root:  docker build -t uim-platform/mes .
FROM alpine:3.20 AS build
RUN apk add --no-cache ldc dub gcc musl-dev openssl-dev zlib-dev
WORKDIR /build/backend
COPY backend/dub.sdl backend/dub.selections.json ./
COPY backend/source/ source/
COPY backend/public/ public/
# String imports: i18n catalogs and Diet templates are compiled into the binary.
COPY backend/data/i18n/ data/i18n/
COPY backend/views/ views/
RUN dub build --compiler=ldc2 --config=defaultRun --build=release

FROM alpine:3.20
RUN apk add --no-cache libgcc openssl zlib && adduser -D -H mes
WORKDIR /app/backend
COPY --from=build /build/backend/build/uim-mes-platform-service ./build/
COPY backend/public/vendor/LICENSE.* /usr/share/licenses/uim-mes-web/
COPY backend/config/ config/
COPY backend/data/seed/ data/seed/
COPY frontend/ /app/frontend/
RUN rm -rf /app/frontend/test /app/frontend/node_modules && mkdir -p data/store && chown -R mes data
USER mes
EXPOSE 8132
# Secrets (MES_JWT_SECRET, MES_ADMIN_PASSWORD, MES_POSTGRES_URL, MES_MONGO_URL) are injected at runtime.
ENV MES_HOST=0.0.0.0 \
    MES_PORT=8132 \
    MES_STORAGE=file \
    MES_STORAGE_PATH=data/store \
    MES_FRONTEND_PATH=/app/frontend
HEALTHCHECK --interval=30s --timeout=3s CMD wget -qO- http://localhost:8132/api/v1/health || exit 1
CMD ["./build/uim-mes-platform-service"]
