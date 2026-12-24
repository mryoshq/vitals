#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

if ! command -v docker >/dev/null 2>&1; then
  echo "Error: docker is required on the server." >&2
  exit 1
fi

TS_HOST=""
if command -v tailscale >/dev/null 2>&1; then
  TS_HOST="$(tailscale status --json 2>/dev/null | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d.get("Self",{}).get("DNSName","").rstrip("."))' 2>/dev/null || true)"
fi

if [ -z "$TS_HOST" ]; then
  read -r -p "Enter your server's Tailscale MagicDNS hostname (e.g. myserver.tail1234.ts.net): " TS_HOST
fi

TS_HOST="${TS_HOST#https://}"
TS_HOST="${TS_HOST#http://}"
TS_HOST="${TS_HOST%/}"

if [ -z "$TS_HOST" ]; then
  echo "Error: Tailscale MagicDNS hostname is required." >&2
  exit 1
fi

NTFY_USER="${NTFY_USER:-vitals}"
NTFY_TOPIC="${NTFY_TOPIC:-vitals-alerts}"
INGEST_TOKEN="$(openssl rand -hex 32)"
CONTROL_TOKEN="$(openssl rand -hex 32)"
NTFY_PASS="$(openssl rand -base64 24 | tr -dc 'A-Za-z0-9' | head -c 24)"

if [ ! -f .env ]; then
  cat > .env << EOF
TZ=UTC
RELAY_PORT=8787
NTFY_PORT=8788
NTFY_BASE_URL=https://${TS_HOST}:8443
VITALS_INGEST_TOKEN=${INGEST_TOKEN}
VITALS_CONTROL_TOKEN=${CONTROL_TOKEN}
NTFY_TOPIC=${NTFY_TOPIC}
NTFY_TOKEN=
OVERHEAT_TEMP_C=90
OVERHEAT_DURATION_SEC=30
RAM_CRITICAL_DURATION_SEC=30
LOW_BATTERY_PERCENT=15
QUOTA_LOW_PERCENT=20
ALERT_COOLDOWN_SEC=900
EOF
  chmod 600 .env
  echo "Created .env (chmod 600)."
else
  echo "Using existing .env (delete .env first to regenerate tokens)."
fi

echo "Starting private ntfy container..."
docker compose up -d ntfy
sleep 2

echo "Provisioning private ntfy user (${NTFY_USER}) and topic (${NTFY_TOPIC})..."
docker exec -e NTFY_PASSWORD="$NTFY_PASS" vitals-ntfy ntfy user add --role=user "$NTFY_USER" 2>/dev/null || true
docker exec vitals-ntfy ntfy access "$NTFY_USER" "$NTFY_TOPIC" rw
TOKEN_OUT="$(docker exec vitals-ntfy ntfy token add --label=vitals-relay "$NTFY_USER" 2>&1 || true)"
NTFY_TOKEN="$(printf '%s\n' "$TOKEN_OUT" | grep -oE 'tk_[A-Za-z0-9]+' | head -n 1 || true)"

if [ -n "$NTFY_TOKEN" ]; then
  python3 -c '
import pathlib, sys
p = pathlib.Path(".env")
token = sys.argv[1]
lines = p.read_text().splitlines()
out = [f"NTFY_TOKEN={token}" if l.startswith("NTFY_TOKEN=") else l for l in lines]
p.write_text("\n".join(out) + "\n")
' "$NTFY_TOKEN"
  chmod 600 .env
fi

echo "Building and starting vitals-relay..."
docker compose up -d --build

echo ""
echo "================================================================"
echo "Next step: Expose BOTH services strictly inside Tailscale HTTPS:"
echo "  tailscale serve --bg --https=443 http://127.0.0.1:8787"
echo "  tailscale serve --bg --https=8443 http://127.0.0.1:8788"
echo ""
echo "Mac Setup (Vitals & QuotaBar -> Settings -> Relay):"
echo "  Relay URL:    https://${TS_HOST}"
echo "  Ingest Token: (see VITALS_INGEST_TOKEN in .env)"
echo ""
echo "iPhone Dashboard (Safari -> Share -> Add to Home Screen):"
echo "  URL:           https://${TS_HOST}"
echo "  Control Token: (see VITALS_CONTROL_TOKEN in .env, optional)"
echo ""
echo "iPhone Private Alerts (ntfy iOS App):"
echo "  Server URL: https://${TS_HOST}:8443"
echo "  Topic:      ${NTFY_TOPIC}"
echo "  Username:   ${NTFY_USER}"
echo "  Password:   ${NTFY_PASS}"
echo "  (Or sign in with Bearer token NTFY_TOKEN from .env)"
echo "================================================================"
