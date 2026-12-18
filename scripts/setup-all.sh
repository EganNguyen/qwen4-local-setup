#!/usr/bin/env bash
# Run the full setup pipeline in order. Idempotent; safe to rerun.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

./scripts/00-check.sh
./scripts/10-install-omlx.sh
./scripts/20-download-models.sh
./scripts/30-start-omlx.sh
./scripts/31-apply-model-settings.sh
./scripts/40-configure-opencode.sh
./scripts/60-verify.sh

echo
echo "ALL DONE: Qwen4-35B-A3B + Pi-LoRA + DFlash2 verified >=100 tok/s."
