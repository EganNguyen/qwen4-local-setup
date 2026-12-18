#!/usr/bin/env python3
"""Benchmark oMLX Qwen4 decode speed with warm-up and assert >= threshold tok/s.

Uses only the Python standard library. Sends streaming /v1/chat/completions
requests and reads generation speed from the oMLX usage block (falls back to
wall-clock timing after first token).
"""
from __future__ import annotations

import argparse
import json
import os
import statistics
import sys
import time
import urllib.error
import urllib.request

PROMPT = (
    "Write a Python implementation of an LRU cache with TTL support, "
    "including unit tests. Output code only, no explanations."
)


def one_request(base_url: str, api_key: str, model: str, max_tokens: int) -> dict:
    body = {
        "model": model,
        "messages": [{"role": "user", "content": PROMPT}],
        "max_tokens": max_tokens,
        "temperature": 0.7,
        "stream": True,
        "stream_options": {"include_usage": True},
        "chat_template_kwargs": {"enable_thinking": False},
    }
    req = urllib.request.Request(
        f"{base_url}/v1/chat/completions",
        data=json.dumps(body).encode(),
        headers={
            "Content-Type": "application/json",
            "Authorization": f"Bearer {api_key}",
        },
    )
    t0 = time.time()
    first_token_at = None
    usage = None
    with urllib.request.urlopen(req, timeout=1800) as resp:
        for raw in resp:
            line = raw.decode("utf-8", "replace").strip()
            if not line.startswith("data:"):
                continue
            data = line[5:].strip()
            if data == "[DONE]":
                break
            try:
                obj = json.loads(data)
            except json.JSONDecodeError:
                continue
            if first_token_at is None:
                for choice in obj.get("choices") or []:
                    delta = choice.get("delta") or {}
                    if delta.get("content") or delta.get("reasoning_content") or delta.get("tool_calls"):
                        first_token_at = time.time()
                        break
            if obj.get("usage"):
                usage = obj["usage"]
    wall = time.time() - t0
    usage = usage or {}
    completion_tokens = int(usage.get("completion_tokens") or max_tokens)
    tps = usage.get("generation_tokens_per_second")
    if tps is None:
        gen_time = wall - ((first_token_at - t0) if first_token_at else 0.0)
        tps = completion_tokens / max(gen_time, 1e-6)
    return {
        "tps": float(tps),
        "completion_tokens": completion_tokens,
        "wall_s": wall,
        "ttft_s": (first_token_at - t0) if first_token_at else None,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=int(os.environ.get("OMLX_PORT", "8000")))
    parser.add_argument("--api-key", default=os.environ.get("OMLX_API_KEY", "sk-local"))
    parser.add_argument("--model", default=os.environ.get("OMLX_MODEL_ID", "Qwen4-35B-A3B-4bit"))
    parser.add_argument("--warmup", type=int, default=2, help="warm-up requests (not scored)")
    parser.add_argument("--runs", type=int, default=3, help="measured requests")
    parser.add_argument("--max-tokens", type=int, default=600)
    parser.add_argument("--min-tps", type=float, default=100.0)
    args = parser.parse_args()

    base_url = f"http://127.0.0.1:{args.port}"
    print(f"Benchmarking {args.model} at {base_url} "
          f"(warmup={args.warmup}, runs={args.runs}, max_tokens={args.max_tokens})")

    try:
        for i in range(args.warmup):
            r = one_request(base_url, args.api_key, args.model, args.max_tokens)
            print(f"  warmup {i + 1}/{args.warmup}: {r['tps']:.1f} tok/s "
                  f"({r['completion_tokens']} tok, wall {r['wall_s']:.2f}s)")
    except urllib.error.HTTPError as e:
        print(f"FAIL: HTTP {e.code}: {e.read().decode('utf-8', 'replace')[:500]}", file=sys.stderr)
        return 1
    except Exception as e:
        print(f"FAIL: {e}", file=sys.stderr)
        return 1

    results = []
    for i in range(args.runs):
        r = one_request(base_url, args.api_key, args.model, args.max_tokens)
        results.append(r)
        print(f"  run {i + 1}/{args.runs}: {r['tps']:.1f} tok/s "
              f"({r['completion_tokens']} tok, wall {r['wall_s']:.2f}s, "
              f"ttft {r['ttft_s']:.2f}s)")

    values = [r["tps"] for r in results]
    median = statistics.median(values)
    print(f"Result: min={min(values):.1f} median={median:.1f} max={max(values):.1f} tok/s "
          f"(threshold >= {args.min_tps:.0f})")
    if median >= args.min_tps:
        print("PASS")
        return 0
    print("FAIL: median below threshold")
    print("Hints: check logs for DFlash attached / LoRA applied; first reload may need extra warmup; "
          "close heavy apps or lower context; see docs/TROUBLESHOOTING.md")
    return 1


if __name__ == "__main__":
    sys.exit(main())
