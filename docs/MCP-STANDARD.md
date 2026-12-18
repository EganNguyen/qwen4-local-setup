# Standard MCP profile for OpenCode + local Qwen4

Local 35B-A3B models have a 131K window here, but large MCP catalogs still hurt:
they inflate every prompt, add noise, and make tool calls less reliable.

Reference measurement on the reference machine: `rea` alone exposes **207
tools**; combined with `browser-control` (25), `rune` (18), `vision` (2) the
catalog was ~252 MCP tools and the first-turn prompt was **15,456 tokens**.
With context 32K this made OpenCode compact after a single tool turn.

## Standard — daily development

| MCP | State | Reason |
|---|---|---|
| `browser-control` | ON | browser automation / web research |
| `vision` | ON | image analysis, only 2 tools |
| `rea` | **OFF** | 207 tool definitions, too noisy for a local model |
| `aep` | **OFF** | was `ECONNREFUSED` on localhost:8004 |
| `atlassian` | **OFF** | requires OAuth sign-in; enable only on demand |

`rune` is **not** an `opencode.jsonc` MCP entry: OpenCode desktop attaches it
as a client-side MCP (`/api/experimental/client-mcp`, 18 tools). It cannot be
disabled by editing the MCP config; disable the Rune integration in the app if
its tools are not wanted.

## Extended — enable only per task

- `atlassian` after signing in
- `rea` when reverse-engineering work needs it
- other specialist MCPs

## Minimal — context saving

- repository filesystem/built-in tools only
- no browser, no optional MCPs

## OpenCode V2 configuration shape

V2 expects servers under `mcp.servers` and uses `"disabled": true` (not
`"enabled": false`). Existing configs with the legacy `mcp.<name>` layout still
work via compatibility, but migrate when editing. Example:
`configs/opencode-mcp-standard.example.jsonc`.

After editing, verify with:

```bash
opencode mcp list
```

Config reloads live in OpenCode V2 (no restart needed); `/reload` forces a full
reload. Disconnecting a server via `/mcps` is session-level and does not change
the config file.

## Prompt token check

After applying the Standard profile, start a new session and inspect the
first-turn `tokens.input` for the assistant message in the OpenCode database,
or watch oMLX logs (`prompt: N`). Keep the fixed prompt well below the
compaction threshold (`context - max(15%, 16K)`; ~111K for 128K context).
