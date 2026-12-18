#!/usr/bin/env bash
# Download base MLX 4-bit model, DFlash2 drafter, and Pi-LoRA PEFT adapter only.
set -euo pipefail

MODELS_DIR="${MODELS_DIR:-$HOME/models}"
BASE_DIR="$MODELS_DIR/Qwen4-35B-A3B-4bit"
DRAFTER_DIR="$MODELS_DIR/Qwen4-35B-A3B-Dflash2"
PI_LORA_DIR="$MODELS_DIR/pi-lora"

mkdir -p "$MODELS_DIR"

hf_dl() {
  # hf_transfer + Xet high performance; --max-workers 16 gave ~50-180 MB/s
  HF_HUB_ENABLE_HF_TRANSFER=1 HF_XET_HIGH_PERFORMANCE=1 \
    uvx --from "huggingface_hub[hf_transfer]" hf download "$@" --max-workers 16
}

count_safetensors() {
  local dir="$1"
  if [[ ! -d "$dir" ]]; then echo 0; return; fi
  find "$dir" -maxdepth 1 -name '*.safetensors' 2>/dev/null | wc -l | tr -d ' '
}

# 1. Base model (~32.2 GB, 7 safetensors shards)
if [[ "$(count_safetensors "$BASE_DIR")" -ge 7 && -f "$BASE_DIR/tokenizer.json" ]]; then
  echo "[skip] base model already present: $BASE_DIR"
else
  echo "[download] mlx-community/Qwen4-35B-A3B-4bit -> $BASE_DIR"
  hf_dl mlx-community/Qwen4-35B-A3B-4bit --local-dir "$BASE_DIR"
fi

# 2. DFlash2 drafter (~0.79 GB)
if [[ -f "$DRAFTER_DIR/model.safetensors" && -f "$DRAFTER_DIR/config.json" ]]; then
  echo "[skip] DFlash2 drafter already present: $DRAFTER_DIR"
else
  echo "[download] RadixArk/Qwen4-35B-A3B-Dflash2 -> $DRAFTER_DIR"
  hf_dl RadixArk/Qwen4-35B-A3B-Dflash2 --local-dir "$DRAFTER_DIR"
fi

# 3. Pi-LoRA PEFT adapter ONLY (~0.4 MB). NEVER download full repo (168 GB).
if [[ -f "$PI_LORA_DIR/adapter_config.json" && -f "$PI_LORA_DIR/adapter_model.safetensors" ]]; then
  echo "[skip] Pi-LoRA adapter already present: $PI_LORA_DIR"
else
  echo "[download] AtomicChat/Qwen4-35B-A3B-Pi-LoRA (adapter files only) -> $PI_LORA_DIR"
  hf_dl AtomicChat/Qwen4-35B-A3B-Pi-LoRA \
    --include adapter_config.json \
    --include adapter_model.safetensors \
    --local-dir "$PI_LORA_DIR"
fi

echo
echo "== Verification"
base_count="$(count_safetensors "$BASE_DIR")"
echo "base safetensors: $base_count (expected 7)"
[[ "$base_count" -ge 7 ]] || { echo "FAIL: base model incomplete" >&2; exit 1; }
[[ -f "$DRAFTER_DIR/model.safetensors" ]] || { echo "FAIL: drafter missing model.safetensors" >&2; exit 1; }
[[ -f "$PI_LORA_DIR/adapter_config.json" && -f "$PI_LORA_DIR/adapter_model.safetensors" ]] \
  || { echo "FAIL: Pi-LoRA adapter files missing" >&2; exit 1; }
du -sh "$BASE_DIR" "$DRAFTER_DIR" "$PI_LORA_DIR"
echo "Models OK"
