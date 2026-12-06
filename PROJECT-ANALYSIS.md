# Project Analysis: OpenCode-Proxy

*Analysis date: 2026-12-06 · Commit: `a95d82a` ("refining for opencode.")*

---

## 1. What This Project Is

**OpenCode-Proxy** is a Python/FastAPI translation proxy that lets an **OpenCode Go
subscription** act as the backend for **Claude Code**. Claude Code speaks the Anthropic
Messages API; OpenCode Go serves many third-party models over OpenAI- or Anthropic-style
endpoints. This proxy sits in the middle so Claude Code thinks it is talking to Anthropic
while actually hitting models from Kimi, GLM, Qwen, MiniMax, DeepSeek, Grok, MiMo, and others.

### Request flow

1. Claude Code points `ANTHROPIC_BASE_URL` at `http://localhost:4000` with a dummy API key.
2. `_route_for()` (`opencode.py:172`) maps the requested Claude tier name
   (`opus` / `sonnet` / `haiku`) to a configured upstream model via `ROUTES`.
3. `anthropic_to_openai()` converts the request body; it is forwarded to the upstream
   endpoint chosen per-model in `config/settings.py` (`MODELS`).
4. `openai_to_anthropic()` (non-streaming) or `stream_gen()` (SSE streaming) converts the
   response back to Anthropic format.
5. Token usage is tracked in memory and persisted to SQLite (`logs/requests.db`).

### Structure (~2,400 LOC)

| Path | LOC | Role |
|---|---|---|
| `opencode.py` | 970 | Main server: routing, bidirectional format conversion, streaming, token accounting |
| `config/settings.py` | 80 | `.env` loading, `MODELS` registry (24 models), `ROUTES`, `get_model_config()` |
| `dashboard/api.py` | 140 | Dashboard endpoints: `/api/stats`, `/api/logs`, `/api/history` |
| `dashboard/display.py` | 207 | Rich terminal UI — token table + scrollable log panel |
| `static/` | ~1,040 | Web dashboard (HTML/CSS/JS), dark/light theme, 5s auto-refresh |

### Key features

- **Model routing** — three tiers (`opus`/`sonnet`/`haiku`) mapped to env-configurable
  upstream models (`OPUS_MAP_MODEL`, `SONNET_MAP_MODEL`, `HAIKU_MAP_MODEL`).
- **Protocol duality** — per-model choice of OpenAI or Anthropic upstream protocol.
- **Extended thinking** — forwards `thinking`, `budget_tokens`, and `effort` parameters.
- **Multimodal** — passes images, PDFs, DOCX, XLSX through; `NO_MULTIMODAL` set
  (`glm-5.1`, `glm-5`) handles models that only accept plain-string content.
- **Web search** — translates native tool calls back into Anthropic `tool_result` format.
- **Two dashboards** — terminal (Rich) and web, with token distribution, cache hit rate,
  success rate, and filterable request history.

### Deployment

- Ports: **4000** (API), **8082** (web dashboard).
- Docker/Podman support (`Dockerfile` + `docker-compose.yml`), persisting `logs/` for SQLite.
- Dependencies: `fastapi`, `uvicorn[standard]`, `httpx`, `rich`, `tiktoken`.
- This fork (`raychorn/opencode-proxy`) of `betri28/opencode-proxy` adds git guardrails
  (pre-push hook, `gh repo set-default`, branch isolation — see `GIT-FORK-INFO.md`) and a
  kept-current model registry (glm-5.3, kimi-k3, qwen3.8-max, gpt-5.6-luna, etc.).

---

## 2. Harness Portability: Can It Serve opencode / hermes / pi / etc.?

**Short answer: yes, with caveats.** The proxy is *client-agnostic* — nothing in
`opencode.py` inspects the caller (no user-agent checks, no `anthropic-version` handling,
no Claude-specific branching). The only coupling is to the **Anthropic Messages wire
format**, not to any specific harness. Any harness that can be pointed at a custom
Anthropic base URL works today.

### What constrains it today

#### 2.1 Model-name routing is the biggest blocker

`_route_for()` does substring matching against `ROUTES`, whose match lists are hardcoded
to `["opus"]`, `["sonnet"]`, `["haiku"]`. Any other model name — `claude-3-5-haiku`,
`gpt-5`, `qwen3-coder` — silently falls through to the **sonnet** default. Harnesses that
send their own model IDs and expect those IDs honored would all be collapsed onto one model.

#### 2.2 No inbound authentication

The `/v1/messages` handler never checks `x-api-key`. Anyone who can reach port 4000 spends
the OpenCode quota. The dashboard API (port 8082) is likewise unauthenticated. Acceptable
for localhost; a problem on a LAN or tunnel.

#### 2.3 Anthropic features dropped on the OpenAI-protocol path

`anthropic_to_openai()` silently discards several request fields:

| Feature | Status |
|---|---|
| `cache_control` breakpoints | **dropped** — no prompt caching on OpenAI-protocol models |
| `metadata.user_id` | dropped |
| `container` / code execution | dropped |
| `service_tier` | dropped |
| `tool_choice: {"type": "none"}` | falls back to `"auto"` (only `tool` and `any` are mapped) |
| `max_tokens` for reasoning models | no `max_completion_tokens` fallback |

The Anthropic-protocol path (minimax, qwen) is near-pass-through and far more faithful.
Harnesses that lean on prompt caching see degraded behavior on OpenAI-protocol models.

#### 2.4 No OpenAI-format ingress

There is no inbound `/v1/chat/completions` endpoint. A harness configured with an OpenAI
provider cannot use this proxy unless pointed at its Anthropic-style endpoint instead.

---

## 3. Proposed Work (phased)

### Phase 1 — Harness-neutral routing *(highest value)*

- Extend `ROUTES` to support explicit model-ID mappings alongside the tier substrings
  (e.g. `"qwen3-coder": "glm-5.3"` in addition to opus/sonnet/haiku).
- Add an optional **passthrough mode**: if the incoming model ID exists verbatim in
  `MODELS`, use it as-is instead of remapping. Keep `_route_for()` as the fallback for
  unknown names.
- Make tier match lists configurable via `.env` rather than hardcoded in `settings.py`.

### Phase 2 — Inbound authentication

- Optional `OPENCODE_PROXY_TOKEN` env var; if set, require a matching `x-api-key` (or
  `Authorization: Bearer`) on `/v1/messages` and the dashboard API. Unset preserves
  current open behavior for local use.

### Phase 3 — Fill conversion gaps

- Map `tool_choice: {"type": "none"}` → `"none"`.
- Pass through `cache_control` where the upstream supports it; at minimum log when it is
  dropped so caching loss is visible in the dashboard.
- Add `max_completion_tokens` fallback for reasoning models.

### Phase 4 (optional) — OpenAI ingress

- A `/v1/chat/completions` endpoint accepting OpenAI format and forwarding natively, for
  harnesses that only speak OpenAI. Reuses existing token tracking and dashboard.

---

## 4. Open Questions

1. **Which harnesses actually matter?** If it is just OpenCode plus one or two others,
   Phase 1 alone may suffice and Phases 3–4 could be skipped.
2. **Does this stay localhost-only?** Determines whether Phase 2 is necessary or premature.
3. **What are "hermes" and "pi" exactly?** Their wire format (Anthropic vs OpenAI) would
   determine the priority of Phase 4.