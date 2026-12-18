# Troubleshooting

## oMLX refuses LoRA + DFlash

Symptom (PUT settings):

```
{"detail": "A LoRA adapter cannot be combined with DFlash."}
```

Cause: upstream validation in `omlx/model_settings.py` (`_LORA_CONFLICTS`
contains `("dflash_enabled", "DFlash")`), or oMLX was upgraded and overwrote
the local patch.

Fix: rerun `./scripts/10-install-omlx.sh` (idempotent; backs up to
`model_settings.py.bak`). Confirm the error is gone by rerunning
`./scripts/31-apply-model-settings.sh`.

Note: `pkill -f "omlx serve"` does NOT stop the server because the process
title is `omlx-server`. Use `./scripts/99-stop-omlx.sh` or
`pkill -x omlx-server`.

## "No LoRA adapter (adapter_config.json) at pi-lora"

`lora_adapter` must be the **absolute path** to the adapter directory
(`$HOME/models/pi-lora`), not the folder name. The script writes the absolute
path.

## OpenCode: "Compaction produced no summary" / "Failed [Tool result an error]"

Symptom: assistant calls a tool with missing arguments (e.g. `subagent` with
no `prompt`) and the next auto-compaction fails with
`Compaction produced no summary`.

Root cause observed in practice: context was set to 32,768 while MCP tool
schemas (especially `rea` with 207 tools) made the fixed prompt ~15.5K tokens.
OpenCode V2 compacts when used tokens reach `context - max(15%, 16K)` ≈ 16.4K,
so compaction fired after one tool turn, then looped and the model returned
tool calls instead of a summary.

Fix:
1. Keep context 131,072 in both oMLX (`max_context_window`) and OpenCode
   (`limit.context` / `limit.input`). Rerun `./scripts/31-apply-model-settings.sh`
   and `./scripts/40-configure-opencode.sh`.
2. Reduce MCP tools — see `docs/MCP-STANDARD.md`.
3. Recover an already-failed session with a manual compaction:
   ```bash
   opencode api post /api/session/<session-id>/compact --data '{}'
   ```
   Then check the session message status becomes `compaction completed` and
   `idle: succeeded`.
4. If the model still emits tool calls while asked to summarize, retry the
   manual compaction; as a fallback configure a cloud model for compaction
   (`agents.compaction.model` in OpenCode config).

## OpenCode does not show the model

- Check server: `curl -H "Authorization: Bearer sk-local" http://127.0.0.1:8000/v1/models`
- Check OpenCode: `opencode models | grep omlx_local`
- Config is at `~/.config/opencode/opencode.jsonc`; rerun
  `./scripts/40-configure-opencode.sh` (it creates a timestamped backup).
- Existing sessions that selected the old `ollama_local/qwen4:...` model must
  switch model in the picker; config changes reload live in OpenCode V2.
- If `~/.config/opencode/opencode.jsonc` contains comments, the script cannot
  parse it as JSON; merge `configs/opencode-provider.json` manually.

## Server fails to start / port 8000 busy

```
ERROR: [Errno 48] Address already in use
```

Run `./scripts/99-stop-omlx.sh`, then start again. If another program owns
port 8000, set `OMLX_PORT=8001` (and update the provider baseURL in OpenCode
or set `OMLX_PORT` during setup).

## Admin API returns 401 / "Invalid API key"

Always start oMLX with `--api-key sk-local` (the start script does). Use
`Authorization: Bearer sk-local` on both `/v1/*` and `/admin/api/*`. If you
change the key via `OMLX_API_KEY`, use the same key in OpenCode provider
config (or edit `configs/opencode-provider.json`).

## First request is slow

Normal: model load ~10 s, MLX kernel compile, SSD n-gram table mmap. The
benchmark does 2 warm-up requests before scoring. Steady state is 122–135 tok/s
for short/medium context.

## Memory pressure / OOM

- Model resident ~20.3–20.9 GB + drafter ~0.8 GB + KV (~20.5 KB/token;
  2.6 GB at 128K). The server runs with `--memory-guard aggressive` so it can
  use up to ~35 GB on a 48 GB Mac (Apple Metal cap ~37.4 GB).
- Close heavy apps (Docker Desktop, ComfyUI) when running long contexts, or
  lower `max_context_window` to 65536 and rerun apply-settings.
- Do NOT "fix" OOM by switching to IQ1 GGUF; see `docs/PERFORMANCE.md`.

## Disk full before/during download

`20-download-models.sh` needs ~33.5 GB for models plus headroom. The preflight
fails below 60 GB free. On the reference machine `go clean -cache` freed
~304 GB; free space in ways appropriate to the machine before downloading.
Never delete user data without confirmation.

## Slow model download

Use the script's download path:
`uvx --from "huggingface_hub[hf_transfer]" hf download ... --max-workers 16`
with `HF_HUB_ENABLE_HF_TRANSFER=1` and `HF_XET_HIGH_PERFORMANCE=1`. Avoid
plain single-connection downloads. For Pi-LoRA, **only** download
`adapter_config.json` and `adapter_model.safetensors` (the repo also hosts
`gguf/` files totaling ~169 GB).

## Homebrew install of oMLX hangs or fails

`brew tap jundot/omlx` clones a large repo and failed with
`fetch-pack: unexpected disconnect` on the reference machine. Use the wheel
install in `10-install-omlx.sh` instead. The wheel ships precompiled native
kernels (`native_kernel_status()` all available); no full Xcode required.
