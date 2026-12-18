# Qwen4-35B-A3B local AI (>=100 tok/s) on Apple Silicon

Reproducible setup that runs **Qwen4-35B-A3B MLX 4-bit** with
**AtomicChat Pi-LoRA (step 070)** and **DFlash2 speculative decoding** on
Apple Silicon macOS, exposed as an OpenAI-compatible server for OpenCode.

Measured on **MacBook Pro M5 Pro** (18-core CPU, 20-core GPU, 48 GB unified
memory, 307 GB/s): **122–135 tok/s** steady decode (600 output tokens),
**~20.3–20.9 GB RAM**, **~33.5 GB** downloaded models.

## What you get

- **oMLX 0.8.6rc2** installed in `~/omlx-env` (Python 3.12 virtualenv)
- Models in `~/models/`:
  - `Qwen4-35B-A3B-4bit` — `mlx-community/Qwen4-35B-A3B-4bit` (~32.2 GB)
  - `Qwen4-35B-A3B-Dflash2` — `RadixArk/Qwen4-35B-A3B-Dflash2` (~0.79 GB drafter)
  - `pi-lora` — `AtomicChat/Qwen4-35B-A3B-Pi-LoRA` PEFT adapter only (~0.4 MB)
- Local server at `http://127.0.0.1:8000/v1` (API key `sk-local`, override with `OMLX_API_KEY`)
- OpenCode provider `omlx_local` → model `omlx_local/Qwen4-35B-A3B-4bit`
- Optional isolated **Pi 0.85.1** client (`pi-qwen4`, `~/.pi-qwen4`) sharing the same oMLX server
- Benchmark script asserting `>=100 tok/s`

## Why this exact stack

| Choice | Reason |
|---|---|
| Qwen4-35B-A3B MoE (~3B active params) | Decode reads only active experts, so 4-bit weights fit M5 Pro memory bandwidth for 100+ tok/s |
| MLX 4-bit instead of Ollama GGUF | Ollama `qwen4:35b-a3b-q4_K_M` measured only **65 tok/s**; MLX + DFlash2 reaches **122–135 tok/s** |
| DFlash2 drafter (4-bit) | Speculative decoding gives ~1.7x speedup: LoRA-only without DFlash2 = 56–72 tok/s |
| Pi-LoRA as runtime PEFT adapter | 410 KB, rank 8, alpha 16, targets layer 39 `q_proj`/`v_proj`; no re-quantization of base weights |
| `qwen4_ple_ssd_offload=true` | Keeps large n-gram table on SSD, resident RAM ~20.3 GB instead of ~34.7 GB |
| 131,072 context | 32K is too small with OpenCode MCP tools; compaction loops at ~16K |

**Do not switch to the smallest GGUF (`AD-IQ1-Quality`, 21.2 GB) for
"stability":** it runs on llama.cpp without DFlash2, has lower tool-calling
quality, and saves almost no runtime RAM (~21 GB vs ~20.3 GB here) while
losing the 100+ tok/s path. See `docs/PERFORMANCE.md`.

## Requirements

- macOS 15+ (tested on macOS 27.0), Apple Silicon
- **M5 Pro / M5 Max recommended** for >=100 tok/s (M4 Pro class is slower)
- **48 GB unified memory recommended** (32 GB is tight; 64 GB ideal)
- **>= 60 GB free disk** before downloading (models ~33.5 GB + oMLX env)
- `uv` (auto-installed by script if missing), `python3`, `curl`
- Optional: `opencode` v2.x

## Quick start

```bash
git clone https://github.com/EganNguyen/qwen4-local-setup.git
cd qwen4-local-setup
./scripts/setup-all.sh
```

Or step by step:

```bash
./scripts/00-check.sh              # hardware / disk checks
./scripts/10-install-omlx.sh       # oMLX wheel + allow LoRA+DFlash patch
./scripts/20-download-models.sh    # base + DFlash2 + Pi-LoRA adapter
./scripts/30-start-omlx.sh         # start server 127.0.0.1:8000
./scripts/31-apply-model-settings.sh
./scripts/40-configure-opencode.sh # add/update omlx_local provider
./scripts/41-configure-pi.sh       # optional: isolated Pi 0.85.1 (~/.pi-qwen4)
./scripts/50-benchmark.py          # must print PASS (>=100 tok/s)
./scripts/60-verify.sh             # config + logs + benchmark
```

Stop server: `./scripts/99-stop-omlx.sh`.

## Expected verification

`./scripts/60-verify.sh` checks:

1. `/v1/models` lists `Qwen4-35B-A3B-4bit`
2. model settings: `max_context_window=131072`, `max_tokens=8192`,
   `qwen4_ple_ssd_offload=true`, `dflash_enabled=true`,
   `lora_adapter=$HOME/models/pi-lora`
3. log lines:
   - `LoRA adapter /.../models/pi-lora: 2 projections`
   - `DFlash enabled for Qwen4-35B-A3B-4bit as a batched drafter`
   - `DFlash drafter attached to engine`
4. benchmark after warm-up >= 100 tok/s

Reference numbers and the logprob proof that the LoRA delta is actually applied
during DFlash verify are in `docs/PERFORMANCE.md`.

## OpenCode notes

- Model id: `omlx_local/Qwen4-35B-A3B-4bit`
- Limits: context 131072, input 131072, output 8192
- Keep MCP lean for a local model; see `docs/MCP-STANDARD.md`
  (`rea` alone exposes 207 tools). In OpenCode V2 use `mcp.servers` and
  `"disabled": true`; `rune` is attached client-side by OpenCode desktop, not
  from `opencode.jsonc`.
- If a session hits a failed compaction, retry manually:
  `opencode api post /api/session/<session-id>/compact --data '{}'`

## Pi coding agent (optional, isolated)

`AtomicChat/Qwen4-35B-A3B-Pi-LoRA` was trained in the Pi coding agent harness.
To run Pi alongside OpenCode without touching `~/.pi/agent` or a global `pi`
install, run:

```bash
./scripts/41-configure-pi.sh   # or: make pi
```

This installs `@earendil-works/pi-coding-agent@0.85.1` into
`~/.local/share/pi-qwen4`, writes `~/.pi-qwen4/{models,settings}.json`
(pointing at the same `http://127.0.0.1:8000/v1` oMLX server, thinking off,
`temperature=0.8`, `top_p=1.0`), and creates `~/.local/bin/pi-qwen4`.

- Run `pi-qwen4` in a clean target repo, or `pi-qwen4 --no-context-files`
  inside this repo (otherwise Pi auto-loads this repo's `AGENTS.md`).
- Avoid running heavy Pi and OpenCode sessions simultaneously against the
  single loaded model.

## Files

- `AGENTS.md` — runbook for AI agents setting this up on a fresh machine
- `scripts/` — idempotent setup/start/settings/benchmark/verify/stop scripts
- `configs/` — oMLX model settings, OpenCode provider block, MCP example
- `patches/` — oMLX patch allowing LoRA + DFlash together
- `docs/PERFORMANCE.md`, `docs/TROUBLESHOOTING.md`, `docs/MCP-STANDARD.md`

## Caveats

- The LoRA + DFlash combination is **blocked by upstream oMLX validation**.
  The install script removes that validation entry from the installed
  `omlx/model_settings.py` (backup created as `.bak`). Upgrading oMLX will
  overwrite this patch — rerun `./scripts/10-install-omlx.sh`.
- It is safe for this adapter (layer 39 `q_proj`/`v_proj`): DFlash verify
  falls back to calling the wrapped module, verified exactly equal to
  LoRA-only greedy logprobs. Re-verify if you change LoRA target modules.
- Pinned versions: oMLX `0.8.6rc2`, MLX `0.32.5`, mlx-lm
  `0.32.3.dev8+g0d4d3d04f`, mlx-vlm `0.8.1`.
- The server is started with `nohup` and does not survive reboot; rerun
  `./scripts/30-start-omlx.sh` after reboot.
