#!/usr/bin/env bash
# Stop the oMLX server.
set -uo pipefail

PIDFILE="${OMLX_PID_FILE:-/tmp/omlx.pid}"

if [[ -f "$PIDFILE" ]]; then
  pid="$(cat "$PIDFILE" 2>/dev/null || true)"
  if [[ -n "${pid:-}" ]]; then
    kill "$pid" 2>/dev/null || true
  fi
  rm -f "$PIDFILE"
fi

# The process title is omlx-server; pkill -f "omlx serve" does not match.
pkill -x omlx-server 2>/dev/null || true
sleep 2

if pgrep -x omlx-server >/dev/null 2>&1; then
  echo "WARN: omlx-server still running:" >&2
  pgrep -fl omlx-server >&2 || true
  exit 1
fi
echo "oMLX stopped"
