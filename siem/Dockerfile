# SIEM - backend (D / vibe.d) serving the Fiori 3 frontend and the /ui web UI.
# Build from the project root:  docker build -t uim-platform/siem .
FROM alpine:3.20 AS build
RUN apk add --no-cache ldc dub gcc musl-dev openssl-dev zlib-dev
WORKDIR /build/backend
COPY backend/dub.sdl ./
COPY backend/source/ source/
COPY backend/public/ public/
# String imports: i18n catalogs and Diet templates are compiled into the binary.
COPY backend/data/i18n/ data/i18n/
COPY backend/views/ views/
COPY backend/public/ public/
RUN dub build --compiler=ldc2 --config=defaultRun --build=release

FROM alpine:3.20
# ldc-runtime: druntime and Phobos, which Alpine links dynamically.
RUN apk add --no-cache ldc-runtime libgcc openssl zlib && adduser -D -H -u 1000 siem
WORKDIR /app/backend
COPY --from=build /build/backend/build/uim-siem-platform-service ./build/
COPY backend/public/vendor/LICENSE.* /usr/share/licenses/uim-siem-web/
COPY backend/config/ config/
COPY backend/data/seed/ data/seed/
COPY frontend/ /app/frontend/
RUN rm -rf /app/frontend/test /app/frontend/node_modules && mkdir -p data/store && chown -R siem data
USER siem
EXPOSE 8175
# Secrets (SIEM_JWT_SECRET, SIEM_ADMIN_PASSWORD, SIEM_POSTGRES_URL, SIEM_MONGO_URL) are injected at runtime.
ENV SIEM_HOST=0.0.0.0 \
    SIEM_PORT=8175 \
    SIEM_STORAGE=file \
    SIEM_STORAGE_PATH=data/store \
    SIEM_FRONTEND_PATH=/app/frontend
HEALTHCHECK --interval=30s --timeout=3s CMD wget -qO- http://localhost:8175/api/v1/health || exit 1
CMD ["./build/uim-siem-platform-service"]
