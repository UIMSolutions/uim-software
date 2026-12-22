# PLM - backend (D / vibe.d) serving the Fiori 3 frontend and the web UI (/ui).
# Build from the project root:  docker build -t uim-platform/plm .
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
RUN apk add --no-cache ldc-runtime libgcc openssl zlib && adduser -D -H -u 1000 plm
WORKDIR /app/backend
COPY --from=build /build/backend/build/uim-plm-platform-service ./build/
COPY backend/config/ config/
COPY backend/data/seed/ data/seed/
COPY frontend/ /app/frontend/
RUN rm -rf /app/frontend/test /app/frontend/node_modules && mkdir -p data/store && chown -R plm data
USER plm
EXPOSE 8131
# Secrets (PLM_JWT_SECRET, PLM_ADMIN_PASSWORD, PLM_POSTGRES_URL, PLM_MONGO_URL) are injected at runtime.
ENV PLM_HOST=0.0.0.0 \
    PLM_PORT=8131 \
    PLM_STORAGE=file \
    PLM_STORAGE_PATH=data/store \
    PLM_FILES_PATH=data/store/files \
    PLM_FRONTEND_PATH=/app/frontend
HEALTHCHECK --interval=30s --timeout=3s CMD wget -qO- http://localhost:8131/api/v1/health || exit 1
CMD ["./build/uim-plm-platform-service"]
