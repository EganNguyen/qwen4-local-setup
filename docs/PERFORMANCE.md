# Performance measurements and verification

## Reference machine

- MacBook Pro (`Mac17,8`), Apple **M5 Pro**
- 18-core CPU (6 super + 12 performance), **20-core GPU**
- **48 GB** unified memory, **307 GB/s** memory bandwidth
- macOS 27.0
- oMLX `0.8.6rc2`, MLX `0.32.5`, mlx-lm `0.32.3.dev8+g0d4d3d04f`, mlx-vlm `0.8.1`

## Models

| Component | Repo | Size on disk |
|---|---|---:|
| Base (MLX 4-bit affine, group 64) | `mlx-community/Qwen4-35B-A3B-4bit` | 32.15 GB |
| Drafter (DFlash2, 4-bit quantized at load) | `RadixArk/Qwen4-35B-A3B-Dflash2` | 0.79 GB |
| Pi-LoRA step 070 (PEFT, rank 8, alpha 16, layer 39 q_proj/v_proj) | `AtomicChat/Qwen4-35B-A3B-Pi-LoRA` | 0.41 MB |

## Decode speed (600 output tokens, prompt ~47 tokens, thinking off)

| Configuration | Measured tok/s | Meets >=100? |
|---|---:|---|
| Ollama GGUF `qwen4:35b-a3b-q4_K_M` (recorded earlier baseline) | 65.1 | No |
| MLX 4-bit + DFlash2, no LoRA | 122.2 | Yes |
| MLX 4-bit + Pi-LoRA, DFlash2 off | 69.7 / 62.1 / 71.9 | No |
| **MLX 4-bit + Pi-LoRA + DFlash2 (this repo)** | **121.9 / 123.9 / 134.5** (another run: 108.4 first, 117.4, 131.6) | **Yes** |

Notes:
- First request after model reload pays load + kernel compile (`model_load_duration` ~10 s); the benchmark script warms up 2 requests before scoring.
- DFlash MTP stats from a representative run: `accept=454/547 (83.0%)`, `tok/cycle=4.17`, `timing[backbone=4458.4ms mtp=41.3ms]`.
- Long contexts are slower: with a ~18K-token prompt, tool-turn responses measured ~56 tok/s; compaction of ~19K prompt measured ~101 tok/s. Keep prompts/tool sets lean.
- Memory: loaded actual `20.33–20.44 GB` (SSD n-gram offload; full model 31.44 GB on disk). KV cache ~20.5 KB/token → ~2.6 GB at 128K context; drafter ~0.8 GB.

## Proof that Pi-LoRA is applied during DFlash verify

`oMLX` upstream refuses LoRA + DFlash (`"A LoRA adapter cannot be combined with
DFlash"`). After patching out that validation, greedy logprobs were compared
over 40 tokens (`temperature=0`, `top_k=0`, thinking off, prompt about using
the bash tool):

- **LoRA + DFlash** vs **LoRA only** (DFlash off): token logprobs identical,
  max |diff| = **0.0**
- **LoRA + DFlash** vs **base (no LoRA) + DFlash**: max |diff| = **0.0504**
  (differences at tokens 1, 2, 5, 11, 15, 17, ...)

So the DFlash verify path includes the LoRA delta exactly, and speed remains
122–135 tok/s. This works because the adapter targets only layer 39
`q_proj`/`v_proj`; the verify path falls back to calling the wrapped module.
Re-verify if you change adapter target modules.

## Why not the smallest quant (AD-IQ1-Quality)?

`AD-IQ1-Quality` is a **standalone GGUF** (21.2 GB) with Pi-LoRA merged in FP32
into layer 39 q/v. It is the lowest-precision build in the repo, runs on
llama.cpp (no DFlash2 path in this setup), and is not for "stability":
runtime memory is ~21 GB vs ~20.3 GB here because the MLX build keeps its
n-gram table on SSD, so there is no RAM win, while tool-calling quality and
speed are worse. Use MLX 4-bit + runtime PEFT adapter + DFlash2.
