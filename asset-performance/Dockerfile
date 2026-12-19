# UIM Asset Performance Management: vibe.d backend + Fiori 3 frontend in one image.
# Build from the module root:  docker build -t uim-platform/asset-performance:2.0.0 .
FROM alpine:3.20 AS build
RUN apk add --no-cache ldc dub gcc musl-dev openssl-dev sqlite-dev libpq-dev
WORKDIR /build/backend
COPY backend/dub.sdl backend/dub.selections.json* ./
COPY backend/config/ config/
COPY backend/source/ source/
COPY backend/views/ views/
COPY backend/public/ public/
RUN dub build --compiler=ldc2 -b release

FROM alpine:3.20
RUN apk add --no-cache libgcc openssl sqlite-libs libpq \
    && adduser -D -u 10001 apm
WORKDIR /app/backend
COPY --from=build /build/backend/build/uim-asset-performance-service ./
COPY backend/public/vendor/LICENSE.* /usr/share/licenses/uim-asset-performance-web/
COPY backend/config/ config/
COPY frontend/ /app/frontend/
RUN mkdir -p /app/backend/data && chown apm /app/backend/data
USER 10001
EXPOSE 8105
ENV APM_HOST=0.0.0.0 \
    APM_PORT=8105 \
    APM_FRONTEND_PATH=/app/frontend \
    APM_STORAGE=file \
    APM_STORAGE_PATH=/app/backend/data/store
VOLUME ["/app/backend/data"]
HEALTHCHECK --interval=30s --timeout=3s CMD wget -qO- http://127.0.0.1:8105/health || exit 1
CMD ["./uim-asset-performance-service"]
