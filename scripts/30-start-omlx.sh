#!/usr/bin/env bash
# Start oMLX in the background and wait until the API is ready.
set -euo pipefail

OMLX_ENV="${OMLX_ENV:-$HOME/omlx-env}"
MODEL_DIR="${MODEL_DIR:-$HOME/models}"
PORT="${OMLX_PORT:-8000}"
API_KEY="${OMLX_API_KEY:-sk-local}"
GUARD="${OMLX_MEMORY_GUARD:-aggressive}"
LOG="${OMLX_LOG:-/tmp/omlx.log}"
PIDFILE="${OMLX_PID_FILE:-/tmp/omlx.pid}"
BASE="http://127.0.0.1:${PORT}"

if curl -sf -H "Authorization: Bearer $API_KEY" "$BASE/v1/models" >/dev/null 2>&1; then
  echo "oMLX already running on 127.0.0.1:${PORT}"
  exit 0
fi

if lsof -nP -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1; then
  echo "FAIL: port ${PORT} is already in use by another process." >&2
  echo "      Stop it or run ./scripts/99-stop-omlx.sh, or set OMLX_PORT." >&2
  exit 1
fi

if [[ ! -x "$OMLX_ENV/bin/omlx" ]]; then
  echo "FAIL: $OMLX_ENV/bin/omlx not found; run ./scripts/10-install-omlx.sh" >&2
  exit 1
fi

echo "Starting oMLX (model-dir=$MODEL_DIR, port=$PORT, guard=$GUARD)..."
nohup "$OMLX_ENV/bin/omlx" serve \
  --model-dir "$MODEL_DIR" \
  --port "$PORT" \
  --memory-guard "$GUARD" \
  --api-key "$API_KEY" \
  --log-level info > "$LOG" 2>&1 &
echo $! > "$PIDFILE"

for _ in $(seq 1 60); do
  if curl -sf -H "Authorization: Bearer $API_KEY" "$BASE/v1/models" >/dev/null 2>&1; then
    echo "oMLX ready at $BASE/v1 (pid $(cat "$PIDFILE"), log $LOG)"
    exit 0
  fi
  sleep 1
done

echo "FAIL: oMLX did not become ready in 60s; log tail:" >&2
tail -30 "$LOG" >&2 || true
exit 1
