#!/usr/bin/env bash
# End-to-end verification: API up, settings applied, >=100 tok/s, logs show LoRA + DFlash.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PORT="${OMLX_PORT:-8000}"
API_KEY="${OMLX_API_KEY:-sk-local}"
MODEL_ID="${OMLX_MODEL_ID:-Qwen4-35B-A3B-4bit}"
LOG="${OMLX_LOG:-/tmp/omlx.log}"
BASE="http://127.0.0.1:${PORT}"

if ! curl -sf -H "Authorization: Bearer $API_KEY" "$BASE/v1/models" >/dev/null; then
  echo "FAIL: oMLX not reachable at $BASE; run ./scripts/30-start-omlx.sh" >&2
  exit 1
fi

MODELS_JSON="$(curl -s -H "Authorization: Bearer $API_KEY" "$BASE/v1/models")"
ADMIN_JSON="$(curl -s -H "Authorization: Bearer $API_KEY" "$BASE/admin/api/models")"
export MODELS_JSON ADMIN_JSON MODEL_ID

python3 - <<'PY'
import json
import os
import sys

model_id = os.environ["MODEL_ID"]
models = json.loads(os.environ["MODELS_JSON"])
ids = [m["id"] for m in models.get("data", [])]
print("models:", ids)
if model_id not in ids:
    print(f"FAIL: {model_id} missing from /v1/models", file=sys.stderr)
    sys.exit(1)

admin = json.loads(os.environ["ADMIN_JSON"])
entry = next((m for m in admin.get("models", []) if m["id"] == model_id), None)
if entry is None:
    print(f"FAIL: {model_id} missing from /admin/api/models", file=sys.stderr)
    sys.exit(1)

s = entry.get("settings") or {}
checks = [
    ("max_context_window == 131072", s.get("max_context_window") == 131072, s.get("max_context_window")),
    ("max_tokens == 8192", s.get("max_tokens") == 8192, s.get("max_tokens")),
    ("qwen4_ple_ssd_offload is true", s.get("qwen4_ple_ssd_offload") is True, s.get("qwen4_ple_ssd_offload")),
    ("dflash_enabled is true", s.get("dflash_enabled") is True, s.get("dflash_enabled")),
    ("dflash_draft_model == Qwen4-35B-A3B-Dflash2",
     s.get("dflash_draft_model") == "Qwen4-35B-A3B-Dflash2", s.get("dflash_draft_model")),
    ("lora_adapter ends with /pi-lora",
     str(s.get("lora_adapter") or "").rstrip("/").endswith("/pi-lora"), s.get("lora_adapter")),
    ("enable_thinking is false", s.get("enable_thinking") is False, s.get("enable_thinking")),
]
ok = True
for name, passed, actual in checks:
    print(("  OK   " if passed else "  FAIL ") + name + f" (actual={actual!r})")
    ok = ok and passed
if not ok:
    sys.exit(1)
print(f"loaded_before_request={entry.get('loaded')} actual_size={entry.get('actual_size_formatted')}")
PY

echo "== Benchmark (also loads model if needed)"
python3 "$ROOT/scripts/50-benchmark.py" --port "$PORT" --api-key "$API_KEY" --model "$MODEL_ID"

echo "== Log evidence"
if [[ -f "$LOG" ]]; then
  if grep -aq "LoRA adapter .*: 2 projections" "$LOG"; then
    echo "  OK   log shows LoRA adapter applied"
  else
    echo "  FAIL log has no 'LoRA adapter ...: 2 projections'" >&2
    exit 1
  fi
  if grep -aq "DFlash drafter attached to engine" "$LOG"; then
    echo "  OK   log shows DFlash drafter attached"
  else
    echo "  FAIL log has no 'DFlash drafter attached to engine'" >&2
    exit 1
  fi
else
  echo "  WARN log file $LOG not found; skipping log checks"
fi

echo "== Pi check (optional)"
PI_WRAPPER="${PI_WRAPPER:-$HOME/.local/bin/pi-qwen4}"
PI_AGENT_DIR="${PI_AGENT_DIR:-$HOME/.pi-qwen4}"
if [[ -x "$PI_WRAPPER" && -f "$PI_AGENT_DIR/models.json" ]]; then
  PI_VER="$("$PI_WRAPPER" --version 2>/dev/null | tr -d '[:space:]' || true)"
  if "$PI_WRAPPER" --list-models omlx_local 2>/dev/null | grep -q "omlx_local.*${MODEL_ID}"; then
    echo "  OK   pi-qwen4 (${PI_VER}) recognizes omlx_local/${MODEL_ID}"
  else
    echo "  FAIL pi-qwen4 (${PI_VER}) did not list omlx_local/${MODEL_ID}" >&2
    exit 1
  fi
else
  echo "  SKIP pi-qwen4 not configured (optional; run ./scripts/41-configure-pi.sh)"
fi

echo "VERIFY OK"
