# AGENTS.md — Runbook for AI agents

Goal: on a fresh Apple Silicon Mac, set up **Qwen4-35B-A3B** locally so that
OpenCode can use it at **>= 100 tok/s** stable decode, using **MLX 4-bit +
AtomicChat Pi-LoRA (step 070) + DFlash2** in **oMLX 0.8.6rc2**.

Follow this file top to bottom. Do not substitute GGUF/IQ1 variants or Ollama;
they do not meet the 100 tok/s target (see `docs/PERFORMANCE.md`).

## 0. Decision rules

- Target stack MUST be: `mlx-community/Qwen4-35B-A3B-4bit` +
  `RadixArk/Qwen4-35B-A3B-Dflash2` + `AtomicChat/Qwen4-35B-A3B-Pi-LoRA`
  (PEFT adapter files only) + oMLX 0.8.6rc2.
- Do NOT download the huge GGUF files in the Pi-LoRA repo; only
  `adapter_config.json` + `adapter_model.safetensors`.
- Do NOT choose `AD-IQ1-Quality` or other GGUF quants for stability: they are
  llama.cpp-only, have no DFlash2, worse tool calling, and similar runtime RAM.
- Keep context at **131072** (not 32768) and output limit **8192**.
- Keep `qwen4_ple_ssd_offload=true` so the model uses ~20.3 GB RAM.
- Report only measured results; if hardware is weaker (e.g. M4 Pro, <48 GB)
  and benchmark is <100 tok/s, report the actual number and do not claim PASS.

## 1. Preflight

```bash
./scripts/00-check.sh
```

Success: macOS arm64, memory >= 32 GB (48 GB recommended; warn on 32 GB),
>= 60 GB free disk. If disk is low: free space first (for example Go build
cache: `go clean -cache` freed 304 GB on the reference machine; ask before
deleting user data). Never delete user data without confirmation.

## 2. Install oMLX + patch

```bash
./scripts/10-install-omlx.sh
```

Does:
- installs `uv` if missing
- creates Python 3.12 venv at `~/omlx-env`
- installs the prebuilt wheel
  `https://github.com/jundot/omlx/releases/download/v0.8.6rc2/omlx-0.8.6rc2-cp312-cp312-macosx_15_0_universal2.whl`
  (do NOT use `brew tap jundot/omlx`; git clone of the tap was slow/hung)
- removes `("dflash_enabled", "DFlash"),` from `_LORA_CONFLICTS` in
  `~/omlx-env/lib/python*/site-packages/omlx/model_settings.py`, backing up
  the file to `model_settings.py.bak`

Success checkpoint: `~/omlx-env/bin/omlx --version` prints `0.8.6rc2` and
the patch script prints `patched` or `already patched`.

If you see `A LoRA adapter cannot be combined with DFlash`, the patch is
missing (often because oMLX was upgraded) — rerun `10-install-omlx.sh`.

## 3. Download models

```bash
./scripts/20-download-models.sh
```

Downloads to `~/models/`:

| Dir | Repo | Expected size |
|---|---|---|
| `Qwen4-35B-A3B-4bit` | `mlx-community/Qwen4-35B-A3B-4bit` | ~32.2 GB, 7 safetensors shards |
| `Qwen4-35B-A3B-Dflash2` | `RadixArk/Qwen4-35B-A3B-Dflash2` | ~0.79 GB |
| `pi-lora` | `AtomicChat/Qwen4-35B-A3B-Pi-LoRA` (`--include adapter_config.json adapter_model.safetensors`) | ~0.4 MB |

Use `uvx --from "huggingface_hub[hf_transfer]" hf download ... --max-workers 16`
for speed. An unauthenticated HF token warning is normal.

Success checkpoint: 7 `.safetensors` in base dir, `model.safetensors` in
drafter dir, both adapter files in `pi-lora`.

## 4. Start server + apply model settings

```bash
./scripts/30-start-omlx.sh
./scripts/31-apply-model-settings.sh
```

Server command (started with nohup, log `/tmp/omlx.log`):

```bash
~/omlx-env/bin/omlx serve \
  --model-dir ~/models --port 8000 \
  --memory-guard aggressive --api-key sk-local --log-level info
```

API auth: `Authorization: Bearer sk-local` (override via `OMLX_API_KEY`).

Settings applied via `PUT /admin/api/models/Qwen4-35B-A3B-4bit/settings`:
`max_context_window=131072`, `max_tokens=8192`, `enable_thinking=false`,
`qwen4_ple_ssd_offload=true`, `dflash_enabled=true`,
`dflash_draft_model=Qwen4-35B-A3B-Dflash2`, `dflash_draft_quant_enabled=true`,
`dflash_draft_quant_weight_bits=4`, `dflash_draft_quant_group_size=64`,
`dflash_verify_mode=adaptive`, `lora_adapter=$HOME/models/pi-lora`
(absolute path required; `"pi-lora"` alone fails with `No LoRA adapter`).

Success: PUT response `success: true`. `requires_reload: true` is normal:
the next inference request reloads the model with the new settings.

## 5. Configure OpenCode

```bash
./scripts/40-configure-opencode.sh
```

Adds/updates provider `omlx_local` in `~/.config/opencode/opencode.jsonc`
(backup created):
- baseURL `http://127.0.0.1:8000/v1`, apiKey `sk-local`
- model id `Qwen4-35B-A3B-4bit`, display name
  `Qwen4 35B A3B + Pi-LoRA (local)`
- capability flags and `limit: {context:131072, input:131072, output:8192}`

Verify: `opencode models | grep omlx_local` shows
`omlx_local/Qwen4-35B-A3B-4bit`.

OpenCode V2 config reloads live; no OpenCode restart is required. Users pick
the model in the session picker; existing sessions still on the old model id
must switch model.

Keep MCP lean for stability: see `docs/MCP-STANDARD.md` (disable `rea` 207
tools, failing `aep`, unauthenticated `atlassian`; `rune` is a client-side MCP
attached by OpenCode desktop and is NOT in `opencode.jsonc`).

### 5b. Optional: Configure Pi coding agent (`pi-qwen4`)

```bash
./scripts/41-configure-pi.sh
```

Installs pinned `@earendil-works/pi-coding-agent@0.85.1` into an isolated
prefix (`~/.local/share/pi-qwen4`), configures `~/.pi-qwen4/{models,settings}.json`
against the same `http://127.0.0.1:8000/v1` oMLX server (`temperature=0.8`,
`top_p=1.0`, `reasoning=false`, `defaultThinkingLevel=off`), and installs the
`~/.local/bin/pi-qwen4` launcher (leaving `~/.pi/agent` and any global `pi`
untouched).

Verify: `pi-qwen4 --list-models omlx_local` lists `Qwen4-35B-A3B-4bit`.
When testing inside this repo, pass `--no-context-files` so Pi does not load
this `AGENTS.md` runbook into context; do not run heavy Pi and OpenCode
sessions concurrently against the single oMLX server.

## 6. Benchmark and verify

```bash
python3 ./scripts/50-benchmark.py   # or ./scripts/60-verify.sh (runs everything)
```

Benchmark sends 2 warm-up + 3 measured streaming requests (600 output tokens
each, thinking disabled, ~47-token prompt) and requires measured tok/s >= 100.
First request after model reload is slower (MLX kernel compile / load, ~108–122
tok/s), so always warm up before judging.

Reference on M5 Pro 20c / 48 GB: 121.9 / 123.9 / 134.5 tok/s (steady).

`60-verify.sh` also checks logs for:
`LoRA adapter ...: 2 projections`, `DFlash drafter attached to engine`,
`DFlash enabled for Qwen4-35B-A3B-4bit`.

## 7. Failure handling

- `Compaction produced no summary` / `Failed [Tool result an error]` in OpenCode:
  context too small relative to MCP tool schemas, or model emitted a malformed
  tool call while compacting. Ensure context 131072 in both oMLX and OpenCode,
  disable heavy MCP servers, then retry compaction:
  `opencode api post /api/session/<id>/compact --data '{}'`.
- `Address already in use`: `./scripts/99-stop-omlx.sh`, then start again.
  Note the process title is `omlx-server`, so `pkill -f "omlx serve"` may not
  match; stop script uses pid file + `pkill -x omlx-server`.
- `load duration` high on first request: normal (SSD n-gram table + compile).
- Model not loaded / OOM: check memory (`memory-guard aggressive` allows more);
  close Docker/ComfyUI or lower context. Do not silently drop to IQ1 quant.
- Full troubleshooting: `docs/TROUBLESHOOTING.md`.
