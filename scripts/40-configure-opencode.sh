#!/usr/bin/env bash
# Add/update the omlx_local provider in OpenCode config (preserves everything else).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CFG="${OPENCODE_CONFIG:-$HOME/.config/opencode/opencode.jsonc}"
mkdir -p "$(dirname "$CFG")"

if [[ -f "$CFG" ]]; then
  backup="${CFG}.bak-$(date +%Y%m%d-%H%M%S)"
  cp "$CFG" "$backup"
  echo "backup: $backup"
fi

CFG="$CFG" ROOT="$ROOT" python3 - <<'PY'
import json
import os
import pathlib

cfg_path = pathlib.Path(os.environ["CFG"])
block = json.loads(pathlib.Path(os.environ["ROOT"], "configs/opencode-provider.json").read_text())

if cfg_path.exists() and cfg_path.read_text().strip():
    try:
        data = json.loads(cfg_path.read_text())
    except json.JSONDecodeError as e:
        raise SystemExit(
            f"FAIL: {cfg_path} is not plain JSON ({e}). Merge configs/opencode-provider.json manually."
        )
else:
    data = {"$schema": "https://opencode.ai/config.json"}

# Keep whichever container style the existing config already uses.
if isinstance(data.get("providers"), dict) and "provider" not in data:
    container = data["providers"]
else:
    container = data.setdefault("provider", {})
container.update(block)
cfg_path.write_text(json.dumps(data, indent=2) + "\n")
print(f"updated {cfg_path} -> provider omlx_local / model Qwen4-35B-A3B-4bit")
PY

if command -v opencode >/dev/null 2>&1; then
  if opencode models 2>/dev/null | grep -q '^omlx_local/Qwen4-35B-A3B-4bit$'; then
    echo "OpenCode recognizes omlx_local/Qwen4-35B-A3B-4bit"
  else
    echo "WARN: OpenCode did not list omlx_local/Qwen4-35B-A3B-4bit yet (config reloads live; check 'opencode models')"
  fi
else
  echo "opencode not installed; config written for later use"
fi

echo
echo "Next: pick 'oMLX (local) -> Qwen4 35B A3B + Pi-LoRA (local)' in OpenCode."
echo "Tip: for stability with a local model, disable heavy MCP servers (see docs/MCP-STANDARD.md)."
