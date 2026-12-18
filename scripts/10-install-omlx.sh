#!/usr/bin/env bash
# Install oMLX from the prebuilt wheel (no slow Homebrew tap clone), then
# patch the installed package so Pi-LoRA and DFlash2 can be enabled together.
set -euo pipefail

OMLX_VERSION="${OMLX_VERSION:-0.8.6rc2}"
OMLX_ENV="${OMLX_ENV:-$HOME/omlx-env}"

if ! command -v uv >/dev/null 2>&1; then
  if [[ -x "$HOME/.local/bin/uv" ]]; then
    export PATH="$HOME/.local/bin:$PATH"
  else
    echo "Installing uv..."
    curl -LsSf https://astral.sh/uv/install.sh | sh
    export PATH="$HOME/.local/bin:$PATH"
  fi
fi

if [[ ! -x "$OMLX_ENV/bin/omlx" ]]; then
  echo "Creating venv $OMLX_ENV (Python 3.12)..."
  uv venv "$OMLX_ENV" --python 3.12
  WHEEL="https://github.com/jundot/omlx/releases/download/v${OMLX_VERSION}/omlx-${OMLX_VERSION}-cp312-cp312-macosx_15_0_universal2.whl"
  echo "Installing $WHEEL ..."
  uv pip install --python "$OMLX_ENV/bin/python" "$WHEEL"
else
  echo "oMLX already installed at $OMLX_ENV (skip wheel install)"
fi

SETTINGS_FILE="$(find "$OMLX_ENV/lib" -path '*/site-packages/omlx/model_settings.py' -print -quit)"
if [[ -z "$SETTINGS_FILE" ]]; then
  echo "FAIL: could not find omlx/model_settings.py under $OMLX_ENV/lib" >&2
  exit 1
fi

python3 - "$SETTINGS_FILE" <<'PY'
import pathlib
import shutil
import sys

path = pathlib.Path(sys.argv[1])
text = path.read_text()
needle = '    ("dflash_enabled", "DFlash"),\n'
if needle in text:
    backup = path.with_name(path.name + ".bak")
    if not backup.exists():
        shutil.copy2(path, backup)
    path.write_text(text.replace(needle, "", 1))
    print(f"patched: removed DFlash/LoRA conflict check in {path}")
else:
    print(f"already patched: {path}")
PY

"$OMLX_ENV/bin/omlx" --version
"$OMLX_ENV/bin/python" -c \
  "from omlx.custom_kernels import native_kernel_status; print('native kernels:', native_kernel_status())" \
  2>/dev/null || echo "WARN: could not query native kernel status"

echo "oMLX install OK"
