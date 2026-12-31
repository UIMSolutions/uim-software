# Extended Warehouse Management - backend (D / vibe.d) serving the Fiori 3 frontend.
FROM alpine:3.20 AS build
RUN apk add --no-cache ldc dub gcc musl-dev openssl-dev zlib-dev
WORKDIR /build/backend
COPY backend/dub.sdl backend/dub.selections.json ./
COPY backend/source/ source/
COPY backend/views/ views/
COPY backend/public/ public/
COPY backend/data/i18n/ data/i18n/
COPY backend/views/ views/
COPY frontend/i18n/ /build/frontend/i18n/
RUN dub build --compiler=ldc2 --config=defaultRun --build=release

FROM alpine:3.20
RUN apk add --no-cache libgcc openssl zlib && adduser -D -H ewm
WORKDIR /app/backend
COPY --from=build /build/backend/build/uim-ewm-platform-service ./build/
COPY backend/public/vendor/LICENSE.* /usr/share/licenses/uim-ewm-web/
COPY backend/config/ config/
COPY backend/data/seed/ data/seed/
COPY frontend/ /app/frontend/
RUN rm -rf /app/frontend/test /app/frontend/node_modules && mkdir -p data/store && chown -R ewm data
USER ewm
EXPOSE 8132
ENV EWM_HOST=0.0.0.0 \
    EWM_PORT=8132 \
    EWM_STORAGE=file \
    EWM_STORAGE_PATH=data/store
HEALTHCHECK --interval=30s --timeout=3s CMD wget -qO- http://localhost:8132/api/v1/health || exit 1
CMD ["./build/uim-ewm-platform-service"]
