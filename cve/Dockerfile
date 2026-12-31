# Build from the project root:  docker build -t uim-platform/cve .
FROM alpine:3.20 AS build
RUN apk add --no-cache ldc dub gcc musl-dev openssl-dev zlib-dev git
WORKDIR /build/backend
COPY backend/dub.sdl backend/dub.selections.json ./
COPY backend/source/ source/
# The text catalogs are compiled into the binary.
COPY frontend/i18n/ /build/frontend/i18n/
RUN dub build --compiler=ldc2 --config=defaultRun --build=release

FROM alpine:3.20
RUN apk add --no-cache ldc-runtime libgcc openssl zlib && adduser -D -H -u 1000 cve
WORKDIR /app/backend
COPY --from=build /build/backend/build/uim-cve-platform-service ./build/
COPY backend/config/ config/
COPY frontend/ /app/frontend/
RUN mkdir -p data/store && chown -R cve data
USER cve
EXPOSE 8180
ENV CVE_SERVER_HOST=0.0.0.0
VOLUME /app/backend/data/store
HEALTHCHECK --interval=30s --timeout=3s CMD wget -qO- http://localhost:8180/api/v1/health || exit 1
CMD ["./build/uim-cve-platform-service"]
