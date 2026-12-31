# PS - backend (D / vibe.d) serving the Fiori 3 frontend.
# Build from the project root:  docker build -t uim-platform/ps .
FROM alpine:3.20 AS build
RUN apk add --no-cache ldc dub git gcc musl-dev openssl-dev zlib-dev
WORKDIR /build/backend
COPY backend/dub.sdl backend/dub.selections.json ./
COPY backend/source/ source/
# String imports: message catalogs, templates and static files of the web interface are compiled into the binary.
COPY backend/data/i18n/ data/i18n/
COPY backend/views/ views/
COPY backend/public/ public/
COPY frontend/i18n/ /build/frontend/i18n/
RUN dub build --compiler=ldc2 --config=defaultRun --build=release

FROM alpine:3.20
# ldc-runtime: druntime and Phobos, which Alpine links dynamically.
RUN apk add --no-cache ldc-runtime libgcc openssl zlib && adduser -D -H -u 1000 ps
WORKDIR /app/backend
COPY --from=build /build/backend/build/uim-ps-platform-service ./build/
COPY backend/config/ config/
COPY backend/data/seed/ data/seed/
COPY frontend/ /app/frontend/
RUN rm -rf /app/frontend/test /app/frontend/node_modules && mkdir -p data/store && chown -R ps data
USER ps
EXPOSE 8121
# Secrets (PS_JWT_SECRET, PS_ADMIN_PASSWORD, PS_POSTGRES_URL, PS_MONGO_URL) are injected at runtime.
ENV PS_HOST=0.0.0.0 \
    PS_PORT=8121 \
    PS_STORAGE=file \
    PS_STORAGE_PATH=data/store \
    PS_FRONTEND_PATH=/app/frontend
HEALTHCHECK --interval=30s --timeout=3s CMD wget -qO- http://localhost:8121/api/v1/health || exit 1
CMD ["./build/uim-ps-platform-service"]
