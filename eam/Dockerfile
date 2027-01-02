# Enterprise Asset Management - backend (D / vibe.d) serving the Fiori 3 frontend and the /ui web UI.
# Build from the project root:  docker build -t uim-platform/eam .
FROM alpine:3.20 AS build
RUN apk add --no-cache ldc dub gcc musl-dev openssl-dev zlib-dev
WORKDIR /build/backend
COPY backend/dub.sdl backend/dub.selections.json ./
COPY backend/source/ source/
COPY backend/public/ public/
# String imports: i18n catalogs and Diet templates are compiled into the binary.
COPY backend/data/i18n/ data/i18n/
COPY backend/views/ views/
COPY backend/public/ public/
RUN dub build --compiler=ldc2 --config=defaultRun --build=release

FROM alpine:3.20
RUN apk add --no-cache libgcc openssl zlib && adduser -D -H eam
WORKDIR /app/backend
COPY --from=build /build/backend/build/uim-eam-platform-service ./build/
COPY backend/public/vendor/LICENSE.* /usr/share/licenses/uim-eam-web/
COPY backend/config/ config/
COPY backend/data/seed/ data/seed/
COPY frontend/ /app/frontend/
RUN rm -rf /app/frontend/test /app/frontend/node_modules && mkdir -p data/store && chown -R eam data
USER eam
EXPOSE 8120
# Secrets (EAM_JWT_SECRET, EAM_ADMIN_PASSWORD, EAM_POSTGRES_URL, EAM_MONGO_URL) are injected at runtime.
ENV EAM_HOST=0.0.0.0 \
    EAM_PORT=8120 \
    EAM_STORAGE=file \
    EAM_STORAGE_PATH=data/store \
    EAM_FRONTEND_PATH=/app/frontend
HEALTHCHECK --interval=30s --timeout=3s CMD wget -qO- http://localhost:8120/api/v1/health || exit 1
CMD ["./build/uim-eam-platform-service"]
