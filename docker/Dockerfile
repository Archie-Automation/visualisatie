# Production image: Flutter web UI + Node API + go2rtc + ffmpeg.
# Build from repo root:
#   docker build -f docker/Dockerfile -t archie-os-stack:latest .
#
# Or via compose from docker/: docker compose up -d --build

# ── Flutter web ──────────────────────────────────────────────────────────────
FROM ghcr.io/cirruslabs/flutter:stable AS flutter
WORKDIR /src/app
COPY app/pubspec.yaml app/pubspec.lock ./
RUN flutter pub get
COPY app/ ./
# Keep this command identical to .github/workflows/ci.yml (flutter-web job).
# Use pubspec version as APP_VERSION (no bump during image build).
RUN VERSION="$(sed -n 's/^version:[[:space:]]*//p' pubspec.yaml | tr -d '\r')" \
  && test -n "$VERSION" \
  && flutter build web --release \
       --dart-define=API_BASE= \
       --dart-define=APP_VERSION="$VERSION" \
       --pwa-strategy=none \
  && printf '%s' "$VERSION" > /tmp/app_version.txt

# ── Backend TypeScript compile ───────────────────────────────────────────────
FROM node:20-alpine AS backend-build
WORKDIR /app
COPY backend/package*.json backend/tsconfig.json ./
# better-sqlite3 has no musl prebuild for current Node 20 — compile it.
RUN apk add --no-cache python3 make g++ \
  && npm ci
COPY backend/src ./src
RUN npm run build

# ── Runtime ──────────────────────────────────────────────────────────────────
FROM node:20-alpine
WORKDIR /app
ENV NODE_ENV=production
ENV WEB_ROOT=/app/web
ENV GO2RTC_AUTO_START=1
ENV GO2RTC_CONFIG_PATH=/media/go2rtc.yaml
ENV MEDIA_BASE_URL=http://127.0.0.1:1984
ENV FFMPEG_PATH=/usr/bin/ffmpeg
ENV LOG_STORE_PATH=/data/logs.db
ENV HVAC_LOCK_STORE_PATH=/data/hvac-locks.json
ENV SPOTIFY_STORE_PATH=/data/spotify.json
# Satel INTEGRA: Python-dienst op 127.0.0.1:8001, gestart door de Node-backend.
ENV SATEL_AUTO_START=1
ENV SATEL_DIR=/app
ENV SATEL_PYTHON=/app/satel-venv/bin/python
ENV SATEL_CONFIG_PATH=/data/satel-config.json

# asterisk: SIP-server voor intercoms; de backend start hem zelf (ASTERISK_AUTO_START).
# asterisk-srtp: DTLS/SRTP voor WebRTC-toestellen (panelen/app).
# python3 blijft staan voor de Satel-dienst (venv hieronder).
RUN apk add --no-cache ffmpeg tini openssl iproute2 asterisk asterisk-srtp python3 \
  && mkdir -p /app/web /media /data /app/satel

COPY --from=alexxit/go2rtc:latest /usr/local/bin/go2rtc /usr/local/bin/go2rtc

COPY backend/package*.json ./
# better-sqlite3: compileer native; Satel: venv + deps. Build-tools daarna weg.
COPY satel/requirements.txt /tmp/satel-requirements.txt
RUN apk add --no-cache make g++ python3-dev gcc musl-dev libffi-dev py3-pip py3-virtualenv \
  && npm ci --omit=dev \
  && virtualenv /app/satel-venv \
  && /app/satel-venv/bin/pip install --no-cache-dir -r /tmp/satel-requirements.txt \
  && rm -f /tmp/satel-requirements.txt \
  && apk del make g++ python3-dev gcc musl-dev libffi-dev py3-pip py3-virtualenv
COPY satel/__init__.py satel/app.py satel/config_schema.py satel/encryption.py satel/protocol.py /app/satel/
COPY --from=backend-build /app/dist ./dist
COPY --from=flutter /src/app/build/web /app/web
COPY --from=flutter /tmp/app_version.txt /app/APP_VERSION
# Embed version for GET /api/version (same string as Flutter dart-define).
ENV APP_VERSION_FILE=/app/APP_VERSION

# entrypoint sets APP_VERSION from file if not already provided
COPY docker/docker-entrypoint.sh /docker-entrypoint.sh
COPY oauth/spotify-callback.html /app/web/spotify-callback.html
RUN chmod +x /docker-entrypoint.sh

EXPOSE 4000 4443 1984 8554 8555/tcp 8555/udp

ENTRYPOINT ["/sbin/tini", "--", "/docker-entrypoint.sh"]
CMD ["node", "dist/index.js"]
