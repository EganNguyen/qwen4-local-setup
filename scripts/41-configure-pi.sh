#!/usr/bin/env bash
# Install pinned Pi coding agent in an isolated prefix and configure ~/.pi-qwen4
# against the shared local oMLX server (leaves ~/.pi/agent and any global pi untouched).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PI_PKG="${PI_PKG:-@earendil-works/pi-coding-agent}"
PI_VERSION="${PI_VERSION:-0.85.1}"
PI_PREFIX="${PI_PREFIX:-$HOME/.local/share/pi-qwen4}"
PI_AGENT_DIR="${PI_AGENT_DIR:-$HOME/.pi-qwen4}"
PI_WRAPPER="${PI_WRAPPER:-$HOME/.local/bin/pi-qwen4}"

PORT="${OMLX_PORT:-8000}"
API_KEY="${OMLX_API_KEY:-sk-local}"
MODEL_ID="${OMLX_MODEL_ID:-Qwen4-35B-A3B-4bit}"

if ! command -v node >/dev/null 2>&1 || ! command -v npm >/dev/null 2>&1; then
  echo "FAIL: node and npm are required (Node >= 22.19.0 for Pi ${PI_VERSION})." >&2
  exit 1
fi

NODE_VER="$(node -p 'process.versions.node')"
NODE_VER="$NODE_VER" python3 - <<'PY'
import os, sys
parts = tuple(int(x) for x in os.environ["NODE_VER"].split(".")[:3])
if parts < (22, 19, 0):
    print(f"FAIL: Node {os.environ['NODE_VER']} < 22.19.0 required by Pi", file=sys.stderr)
    sys.exit(1)
PY
echo "node: v${NODE_VER}"

PI_BIN="${PI_PREFIX}/node_modules/.bin/pi"
CURRENT_VER=""
if [[ -x "$PI_BIN" ]]; then
  CURRENT_VER="$(PI_CODING_AGENT_DIR="$PI_AGENT_DIR" "$PI_BIN" --version 2>/dev/null | tr -d '[:space:]' || true)"
fi

if [[ "$CURRENT_VER" == "$PI_VERSION" ]]; then
  echo "pi ${PI_VERSION} already installed at ${PI_PREFIX}"
else
  echo "== Installing ${PI_PKG}@${PI_VERSION} into ${PI_PREFIX}"
  mkdir -p "$PI_PREFIX"
  npm install --prefix "$PI_PREFIX" --no-audit --no-fund "${PI_PKG}@${PI_VERSION}"
  CURRENT_VER="$(PI_CODING_AGENT_DIR="$PI_AGENT_DIR" "$PI_BIN" --version 2>/dev/null | tr -d '[:space:]' || true)"
  if [[ "$CURRENT_VER" != "$PI_VERSION" ]]; then
    echo "FAIL: expected pi ${PI_VERSION}, got '${CURRENT_VER}'" >&2
    exit 1
  fi
fi

mkdir -p "$PI_AGENT_DIR"

backup_if_exists() {
  local f="$1"
  if [[ -f "$f" ]]; then
    local bak="${f}.bak-$(date +%Y%m%d-%H%M%S)"
    cp "$f" "$bak"
    echo "backup: $bak"
  fi
}

MODELS_DST="${PI_AGENT_DIR}/models.json"
SETTINGS_DST="${PI_AGENT_DIR}/settings.json"
backup_if_exists "$MODELS_DST"
backup_if_exists "$SETTINGS_DST"

ROOT="$ROOT" MODELS_DST="$MODELS_DST" SETTINGS_DST="$SETTINGS_DST" \
PORT="$PORT" API_KEY="$API_KEY" MODEL_ID="$MODEL_ID" python3 - <<'PY'
import json
import os
import pathlib

root = pathlib.Path(os.environ["ROOT"])
port = os.environ["PORT"]
api_key = os.environ["API_KEY"]
model_id = os.environ["MODEL_ID"]

models_cfg = json.loads((root / "configs/pi-models.json").read_text())
prov = models_cfg["providers"]["omlx_local"]
prov["baseUrl"] = f"http://127.0.0.1:{port}/v1"
prov["apiKey"] = api_key
prov["models"][0]["id"] = model_id

settings_cfg = json.loads((root / "configs/pi-settings.json").read_text())
settings_cfg["defaultModel"] = model_id

pathlib.Path(os.environ["MODELS_DST"]).write_text(json.dumps(models_cfg, indent=2) + "\n")
pathlib.Path(os.environ["SETTINGS_DST"]).write_text(json.dumps(settings_cfg, indent=2) + "\n")
print(f"wrote {os.environ['MODELS_DST']}")
print(f"wrote {os.environ['SETTINGS_DST']}")
PY

mkdir -p "$(dirname "$PI_WRAPPER")"
cat > "$PI_WRAPPER" <<EOF
#!/usr/bin/env bash
export PI_CODING_AGENT_DIR="${PI_AGENT_DIR}"
exec "${PI_BIN}" "\$@"
EOF
chmod +x "$PI_WRAPPER"
echo "installed launcher: ${PI_WRAPPER}"

if PI_CODING_AGENT_DIR="$PI_AGENT_DIR" "$PI_BIN" --list-models 2>/dev/null | grep -q "omlx_local.*${MODEL_ID}"; then
  echo "Pi ${PI_VERSION} recognizes omlx_local/${MODEL_ID}"
else
  echo "WARN: Pi did not list omlx_local/${MODEL_ID}; check '${PI_WRAPPER} --list-models'" >&2
fi

echo
echo "Next:"
echo "  Run 'pi-qwen4' in a clean project directory (or 'pi-qwen4 --no-context-files' inside this repo)."
if ! command -v pi-qwen4 >/dev/null 2>&1; then
  echo "  Note: add '$(dirname "$PI_WRAPPER")' to PATH to call 'pi-qwen4' directly."
fi
