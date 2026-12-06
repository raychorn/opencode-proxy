This file provides guidance to OpenCode when working with code in this repository (`opencode-proxy`).

# OpenCode Instructions (opencode-proxy)

## Project Hygiene

- **Clean Project Root:** The repository root is reserved for existing top-level
  files only (`opencode.py`, `README.md`, `LICENSE`, config/docker files). Do NOT
  create new files or directories in the project root without explicit operator
  approval in the current turn. Scratch artifacts (reports, analyses, notes) belong
  in a dedicated untracked location — prefer `docs/` (gitignored) or `/tmp/opencode`
  for ephemeral output — unless the operator explicitly asks for the file to be
  committed and where it should live.
  
## Git & Pull Request Guardrails (opencode-proxy)
*(Apply these rules ONLY when working inside the `opencode-proxy` repository.)*

- **NEVER** create, open, or merge a Pull Request (`gh pr create`, `gh pr merge`, or via API/MCP) without explicit operator approval in the current turn.
- **NEVER** reference or target `upstream` or `betri28/opencode-proxy` in any command (blocked by runtime permissions).
- **Working Branch:** Perform all development work on `main` (or feature branches branched off `main`) bound to `origin` (`raychorn/opencode-proxy`).
- **Upstream Sync:** Do not run `git fetch upstream` or touch `master`; the operator handles all upstream syncs manually.

## Container Runtime (Podman)

- This environment runs **Podman** (rootless) instead of Docker.
- **NEVER** run `docker` or `docker-compose` commands directly; always substitute `podman` and `podman-compose` (or `podman compose`).
- Existing `Dockerfile` and `docker-compose.yml` files in this repository are compatible with Podman, but do not modify them to hardcode Podman-specific syntax unless explicitly requested (keep them clean for upstream compatibility).
- Prefer rootless container execution and verify port bindings (`4000` and `8082`) do not conflict with running user systemd Quadlet services.

## Web Search & Scraping (`vps-web` MCP)
* **Pacing & Rate Limits:** `vps-web.web_search` is backed by DuckDuckGo from a datacenter IP and enforces strict burst rate limits (~60-second cooldown after rapid consecutive queries). Never issue parallel or rapid-fire `web_search` tool calls—run at most one search per turn, wait for results, and space sequential searches by at least 2–3 seconds.
* **Query Formatting:** Use concise, unquoted keyword queries (3–6 words). Avoid exact-phrase quotes (`"..."`) or special regex/code brackets (`[]`, `()`) unless necessary, as upstream search parsers may reject them.
* **Cooldown Handling:** If `web_search` returns a rate-limit or empty-result error, do not retry immediately in a tight loop. Wait at least 60 seconds before issuing another search, or use `fetch_clean` directly on known documentation URLs in the meantime.
* **Fetch Preference:** Always prefer `vps-web.fetch_clean` over `vps-web.fetch_raw` to conserve context tokens. Use `fetch_raw` (with a targeted `css_selector`) only when inspecting DOM markup or embedded JSON blobs.

## Workspace & Service Boundaries

- **Project Scope Only:** Restrict all file reads, edits, and searches strictly to `~/Projects/opencode-proxy`. Do not inspect `~/.config/containers/systemd/`, `~/.config/systemd/`, or other host directories.
- **No Host Service Management:** Never run `systemctl` commands or attempt to inspect, stop, or restart host systemd Quadlet services.
- **Container Runtime:** Use rootless `podman` / `podman-compose` (never `docker`) only when explicitly requested for local testing inside this repository.

## Running the Application

```bash
# Install dependencies
pip install -r requirements.txt

# Run the proxy server
python opencode.py
```

Server starts on:
- **API**: http://localhost:4000
- **Web Dashboard**: http://localhost:8082

## Configuration

Configuration is managed through `.env` file (create from `.env.example`):

```bash
cp .env.example .env
```

Key environment variables:
- `OPENCODE_PROXY` - Proxy server URL
- `OPENCODE_API_KEY` - API key for OpenCode service
- `OPUS_MAP_MODEL` - Model for opus route (default: `kimi-k2.6`)
- `SONNET_MAP_MODEL` - Model for sonnet route (default: `glm-5.1`)
- `HAIKU_MAP_MODEL` - Model for haiku route (default: `minimax-m2.5`)

Optional server overrides:
- `OPENCODE_HOST` - Bind address (default: `0.0.0.0`)
- `OPENCODE_PORT` - API port (default: `4000`)
- `OPENCODE_WEB_PORT` - Web UI port (default: `8082`)

## Architecture

### Entry Point
- `opencode.py` - Main FastAPI server with request routing and token tracking

### Configuration Module (`config/`)
- `__init__.py` - Exports: `API_BASE_OPENAI`, `API_BASE_ANTHROPIC`, `HOST`, `PORT`, `WEB_PORT`, `MODELS`, `ROUTES`, `get_model_config`, `API_KEY`, `PROXY`
- `settings.py` - Loads environment variables from `.env`, defines:
  - `PROXY` and `API_KEY` (secrets)
  - `MODELS` (model endpoints and protocols)
  - `ROUTES` (model name mappings, built from env vars)
  - `get_model_config()` - Returns merged config for a model

### Dashboard Module (`dashboard/`)
- `__init__.py` - Exports: `register_dashboard`, `log`, `RichLogHandler`, `build_display`, `start_input_thread`
- `api.py` - Dashboard API endpoints: stats, logs, history, static file serving
- `display.py` - Rich terminal display: token usage table, log panel, keyboard input (j/k/g/G/arrows)

### Request Flow
1. Request comes to `/v1/messages` or `/anthropic/v1/messages`
2. `_route_for()` maps model name to route config using `ROUTES`
3. `get_model_config()` gets endpoint and protocol for the model
4. Request is forwarded to the appropriate endpoint (OpenAI or Anthropic protocol)
5. Response is converted between Anthropic and OpenAI formats
6. `/v1/messages/count_tokens` estimates token count without forwarding

### Token Tracking
- Non-streaming: Uses actual `usage` from API response
- Streaming: Estimates input tokens, reads actual usage from SSE events when available
- Stored in SQLite database (`logs/requests.db`)
- Terminal display via Rich (`dashboard/display.py`)
- Web dashboard via API endpoints (`dashboard/api.py`)

### Web Dashboard
- Static files in `static/` directory
- Token usage stats and request history via API endpoints

## Git, Security & Pull Request Guardrails

- **NEVER** create, open, or merge a Pull Request (`gh pr create`, `gh pr merge`, or via API/MCP) without explicit operator approval in the current turn.
- **NEVER** reference or target `upstream` or `betri28/opencode-proxy` in any command (enforced by runtime permissions).
- **Working Branch:** Perform all development work exclusively on `main` (or feature branches branched off `main`) bound to `origin` (`raychorn/opencode-proxy`).
- **Upstream Sync:** Do not run `git fetch upstream` or touch `master`; the operator handles all upstream syncs manually.
- **Secrets:** Never read, print, or commit `.env` or `logs/requests.db`; use `.env.example` when inspecting configuration keys.
