#!/usr/bin/env bash
# Preflight checks: hardware, macOS, disk, basic tools.
set -euo pipefail

MIN_FREE_GB="${MIN_FREE_GB:-60}"
MIN_MEM_GB="${MIN_MEM_GB:-32}"
fail=0

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "FAIL: macOS required (detected $(uname -s))" >&2
  exit 1
fi

arch="$(uname -m)"
if [[ "$arch" != "arm64" ]]; then
  echo "FAIL: Apple Silicon (arm64) required (detected $arch)" >&2
  exit 1
fi

mem_bytes="$(sysctl -n hw.memsize)"
mem_gb=$((mem_bytes / 1024 / 1024 / 1024))
chip="$(sysctl -n machdep.cpu.brand_string 2>/dev/null || echo unknown)"
macos="$(sw_vers -productVersion 2>/dev/null || echo unknown)"

echo "macOS: $macos ($arch)"
echo "Chip : $chip"
echo "RAM  : ${mem_gb} GB"

if (( mem_gb < MIN_MEM_GB )); then
  echo "FAIL: need >= ${MIN_MEM_GB} GB unified memory (have ${mem_gb} GB)" >&2
  fail=1
elif (( mem_gb < 48 )); then
  echo "WARN: 48 GB recommended; ${mem_gb} GB may be tight for 128K context + 32GB weights"
fi

avail_kb="$(df -k /System/Volumes/Data 2>/dev/null | awk 'NR==2 {print $4}')"
if [[ -z "${avail_kb:-}" ]]; then
  avail_kb="$(df -k / | awk 'NR==2 {print $4}')"
fi
free_gb=$((avail_kb / 1024 / 1024))
echo "Disk : ${free_gb} GB free"

if (( free_gb < MIN_FREE_GB )); then
  echo "FAIL: need >= ${MIN_FREE_GB} GB free disk (have ${free_gb} GB)" >&2
  echo "      Models alone need ~33.5 GB. Free space before continuing." >&2
  fail=1
fi

for cmd in python3 curl; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "FAIL: '$cmd' not found in PATH" >&2
    fail=1
  fi
done

if command -v uv >/dev/null 2>&1 || [[ -x "$HOME/.local/bin/uv" ]]; then
  echo "uv   : ok"
else
  echo "uv   : missing (10-install-omlx.sh will install it)"
fi

if command -v opencode >/dev/null 2>&1; then
  echo "opencode: $(opencode --version 2>/dev/null | head -1)"
else
  echo "opencode: not found (optional; 40-configure-opencode.sh still writes config)"
fi

if (( fail != 0 )); then
  echo "PREFLIGHT FAILED" >&2
  exit 1
fi
echo "PREFLIGHT OK"
