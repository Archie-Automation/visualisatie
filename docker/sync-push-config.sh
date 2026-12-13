#!/usr/bin/env sh
# Publieke Firebase-clientconfig van Archie Cloud → docker/.env (FCM_CLIENT_CONFIG).
# De servicesleutel blijft alleen op de cloud-VPS; elke gekoppelde NUC hoeft die niet.
set -eu

cd "$(dirname "$0")"
DOCKER_DIR="$(pwd)"
envf="$DOCKER_DIR/.env"

[ -f "$envf" ] || exit 0
grep -qE '^(WG_ADDRESS|REMOTE_URL)=' "$envf" 2>/dev/null || exit 0

enroll_url="${ARCHIE_CLOUD_ENROLL:-}"
if [ -z "$enroll_url" ]; then
  enroll_url="$(grep '^ARCHIE_CLOUD_ENROLL=' "$envf" 2>/dev/null | head -n 1 | cut -d= -f2- | tr -d '\r' || true)"
fi
[ -n "$enroll_url" ] || enroll_url="https://enroll.archie-cloud.com"
enroll_url="${enroll_url%/}"

cfg="$(curl -fsS --max-time 15 "${enroll_url}/push/config" 2>/dev/null)" || exit 0

python3 - "$envf" "$cfg" <<'PY'
import json, re, sys
from pathlib import Path

envf = Path(sys.argv[1])
try:
    d = json.loads(sys.argv[2])
except Exception:
    sys.exit(0)
keys = ("apiKey", "appId", "projectId", "messagingSenderId")
if not all(isinstance(d.get(k), str) and d[k] for k in keys):
    sys.exit(0)
compact = json.dumps({k: d[k] for k in keys}, separators=(",", ":"))
text = envf.read_text(encoding="utf-8") if envf.exists() else ""
line = f"FCM_CLIENT_CONFIG={compact}"
if re.search(r"^FCM_CLIENT_CONFIG=", text, re.M):
    new = re.sub(r"^FCM_CLIENT_CONFIG=.*$", line, text, count=1, flags=re.M)
else:
    new = text.rstrip("\n") + ("\n" if text else "") + line + "\n"
if new != text:
    envf.write_text(new, encoding="utf-8")
    print("FCM_CLIENT_CONFIG bijgewerkt")
PY