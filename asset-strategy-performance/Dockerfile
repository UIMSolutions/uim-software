# ASP - backend (D / vibe.d) serving the Fiori 3 frontend and the web UI (/ui).
# Build from the project root:  docker build -t uim-platform/asp .
FROM alpine:3.20 AS build
RUN apk add --no-cache ldc dub gcc musl-dev openssl-dev zlib-dev
WORKDIR /build/backend
COPY backend/dub.sdl ./
COPY backend/source/ source/
# String imports: i18n catalogs, Diet templates and the web UI assets are compiled into the binary.
COPY backend/data/i18n/ data/i18n/
COPY backend/views/ views/
COPY backend/public/ public/
RUN dub build --compiler=ldc2 --config=defaultRun --build=release

FROM alpine:3.20
# ldc-runtime: druntime and Phobos, which Alpine links dynamically.
RUN apk add --no-cache ldc-runtime libgcc openssl zlib && adduser -D -H -u 1000 asp
WORKDIR /app/backend
COPY --from=build /build/backend/build/uim-asset-strategy-performance-platform-service ./build/
COPY backend/config/ config/
COPY backend/data/seed/ data/seed/
COPY frontend/ /app/frontend/
RUN rm -rf /app/frontend/test /app/frontend/node_modules && mkdir -p data/store && chown -R asp data
USER asp
EXPOSE 8105
# Secrets (ASP_JWT_SECRET, ASP_ADMIN_PASSWORD, ASP_POSTGRES_URL, ASP_MONGO_URL) are injected at runtime.
ENV ASP_HOST=0.0.0.0 \
    ASP_PORT=8105 \
    ASP_STORAGE=file \
    ASP_STORAGE_PATH=data/store \
    ASP_FILES_PATH=data/store/files \
    ASP_FRONTEND_PATH=/app/frontend
HEALTHCHECK --interval=30s --timeout=3s CMD wget -qO- http://localhost:8105/api/v1/health || exit 1
CMD ["./build/uim-asset-strategy-performance-platform-service"]
