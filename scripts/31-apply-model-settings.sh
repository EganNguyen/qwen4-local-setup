#!/usr/bin/env bash
# Apply per-model inference settings: 128K context, DFlash2, Pi-LoRA, SSD offload.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODEL_ID="${OMLX_MODEL_ID:-Qwen4-35B-A3B-4bit}"
PORT="${OMLX_PORT:-8000}"
API_KEY="${OMLX_API_KEY:-sk-local}"
PI_LORA_DIR="${PI_LORA_DIR:-$HOME/models/pi-lora}"
BASE="http://127.0.0.1:${PORT}"

if [[ ! -f "$PI_LORA_DIR/adapter_config.json" ]]; then
  echo "FAIL: Pi-LoRA adapter not found at $PI_LORA_DIR (run ./scripts/20-download-models.sh)" >&2
  exit 1
fi

PAYLOAD="$(PI_LORA_DIR="$PI_LORA_DIR" python3 - "$ROOT/configs/omlx-model-settings.json" <<'PY'
import json
import os
import sys

data = json.load(open(sys.argv[1]))
data["lora_adapter"] = os.environ["PI_LORA_DIR"]
print(json.dumps(data))
PY
)"

RESP="$(curl -sS -X PUT \
  -H "Authorization: Bearer $API_KEY" \
  -H "Content-Type: application/json" \
  -d "$PAYLOAD" \
  "$BASE/admin/api/models/${MODEL_ID}/settings")"

python3 - "$RESP" <<'PY'
import json
import sys

raw = sys.argv[1]
try:
    data = json.loads(raw)
except Exception:
    print("FAIL: non-JSON response:", raw[:500], file=sys.stderr)
    sys.exit(1)
if not data.get("success"):
    print("FAIL:", data.get("detail") or data, file=sys.stderr)
    print("Hint: 'A LoRA adapter cannot be combined with DFlash' means the oMLX patch is missing; rerun 10-install-omlx.sh", file=sys.stderr)
    sys.exit(1)
s = data.get("settings", {})
keys = [
    "max_context_window", "max_tokens", "enable_thinking",
    "qwen4_ple_ssd_offload", "dflash_enabled", "dflash_draft_model",
    "lora_adapter",
]
print("applied:", {k: s.get(k) for k in keys})
print("requires_reload:", data.get("requires_reload"), "(next inference request reloads the model)")
PY
