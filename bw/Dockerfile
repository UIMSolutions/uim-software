# BW - backend (D / vibe.d) serving the Fiori 3 frontend and the /ui web UI.
# Build from the project root:  docker build -t uim-platform/bw .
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
RUN apk add --no-cache ldc-runtime libgcc openssl zlib && adduser -D -H -u 1000 bw
WORKDIR /app/backend
COPY --from=build /build/backend/build/uim-bw-platform-service ./build/
COPY backend/config/ config/
COPY backend/data/seed/ data/seed/
COPY frontend/ /app/frontend/
RUN rm -rf /app/frontend/test /app/frontend/node_modules && mkdir -p data/store && chown -R bw data
USER bw
EXPOSE 8290
# Secrets (BW_JWT_SECRET, BW_ADMIN_PASSWORD, BW_POSTGRES_URL, BW_MONGO_URL) are injected at runtime.
ENV BW_HOST=0.0.0.0 \
    BW_PORT=8290 \
    BW_STORAGE=file \
    BW_STORAGE_PATH=data/store \
    BW_FRONTEND_PATH=/app/frontend
HEALTHCHECK --interval=30s --timeout=3s CMD wget -qO- http://localhost:8290/api/v1/health || exit 1
CMD ["./build/uim-bw-platform-service"]
