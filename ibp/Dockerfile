# Integrated Business Planning - backend (D / vibe.d) serving the Fiori 3 frontend.
FROM alpine:3.20 AS build
RUN apk add --no-cache ldc dub gcc musl-dev openssl-dev zlib-dev
WORKDIR /build/backend
COPY backend/dub.sdl backend/dub.selections.json ./
COPY backend/source/ source/
COPY backend/data/i18n/ data/i18n/
RUN dub build --compiler=ldc2 --config=defaultRun --build=release

FROM alpine:3.20
RUN apk add --no-cache libgcc openssl zlib && adduser -D -H ibp
WORKDIR /app/backend
COPY --from=build /build/backend/build/uim-ibp-platform-service ./build/
COPY backend/config/ config/
COPY backend/data/seed/ data/seed/
COPY frontend/ /app/frontend/
RUN rm -rf /app/frontend/test /app/frontend/node_modules && mkdir -p data/store && chown -R ibp data
USER ibp
EXPOSE 8132
ENV IBP_HOST=0.0.0.0 \
    IBP_PORT=8132 \
    IBP_STORAGE=file \
    IBP_STORAGE_PATH=data/store
HEALTHCHECK --interval=30s --timeout=3s CMD wget -qO- http://localhost:8132/api/v1/health || exit 1
CMD ["./build/uim-ibp-platform-service"]
