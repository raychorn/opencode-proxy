This file provides guidance to OpenCode when working with code in this repository (`opencode-proxy`).

# OpenCode Instructions (opencode-proxy)

## Project Hygiene

- **Clean Project Root:** The repository root is reserved for existing top-level
  files only (`opencode.py`, `README.md`, `LICENSE`, config/docker files). Do NOT
  create new files or directories in the project root without explicit operator
  approval in the current turn. Scratch artifacts (reports, analyses, notes) belong
  in a dedicated untracked location — prefer `/tmp/opencode`
  for ephemeral output — unless the operator explicitly asks for the file to be
  committed and where it should live.

### Python Module Size & Layout

- **Size target:** ~300–500 lines per Python module (soft target). Split only when a module exceeds ~600–800 lines, and split by responsibility rather than line count alone.
- **Extraction layout:** When reducing the size of a Python source file, place the extracted code modules in a sub-directory called `python/`, inside a named package derived from the source file's name (e.g., `opencode.py` → `python/opencode/routing.py`, `python/opencode/converters.py`).
- **Entry-point preservation:** The original top-level file remains the entry point; it should re-export or delegate to the package so run commands (`python opencode.py`) and existing imports stay valid.
- **No new root clutter:** `python/` is the only new top-level directory permitted for code extraction, keeping the Clean Project Root rule intact.

### Python 3.15 Typing & Formatting Standards (`opencode-proxy`)

When adding or modifying code in `opencode-proxy`, strictly adhere to the following rules and patterns:

#### Core Typing Conventions
* **Target Version:** Write all annotations for Python 3.15.
* **Built-in Generics:** Use standard built-in collection types directly (`list[int]`, `dict[str, float]`, `tuple[int, ...]`, `set[str]`). Never import `List`, `Dict`, `Tuple`, or `Set` from `typing`.
* **Abstract Collections:** Import abstract base classes (`Sequence`, `Iterable`, `Mapping`, `Callable`) from `collections.abc`, never from `typing`.
* **Union & Optional Syntax:** Use the pipe operator (`|`) for unions (`int | str`) instead of `Union`. Always place `None` last (`str | None`) and never use `Optional`.
* **Modern Generics & Type Aliases:** Use PEP 695 inline type parameter syntax (`def first[T](items: Sequence[T]) -> T:`) and the `type` statement (`type HeaderMap = dict[str, str]`) instead of `TypeVar` or `TypeAlias`.
* **Self Returns:** Annotate methods returning `self` or class instances in constructors/builders with `typing.Self`.

#### Function Signatures & Types
* **Abstract Inputs, Concrete Outputs:** Annotate function parameters with general abstract types (`Iterable[str]`, `Mapping[str, object]`) and return values with specific concrete types (`list[str]`, `dict[str, object]`).
* **Avoid Union Returns:** Return a single concrete type or raise an exception rather than returning unrelated union types (e.g., avoid `int | str`).
* **Structural Subtyping:** Prefer `typing.Protocol` over rigid inheritance when defining expected interfaces.
* **Numeric Tower:** Use `float` alone rather than `int | float` when accepting both numeric types.
* **`object` vs. `Any`:** Use `object` for arbitrary values where type safety should be preserved; use `Any` only as a last resort when interacting with dynamic untyped structures.

#### Logic, Imports & Line Formatting
* **Explicit Boolean Parentheses:** Always wrap compound boolean expressions and individual comparison clauses in explicit parentheses for clarity.
* **Import Grouping & Length Sorting:** Group imports into standard library, third-party, and `opencode-proxy` local blocks separated by a single blank line. Within each group, sort import lines by character length from shortest to longest.
* **Vertical Parameter Stacking (3+ Parameters):** When a function or method signature has **3 or more parameters**, format it vertically with **one parameter per line**, indented by 4 spaces, and include a trailing comma after the final parameter. Place the closing parenthesis and return type (`) -> ReturnType:`) on their own dedicated line.
* **Preserve Line Length Elsewhere:** Outside of multi-parameter function signatures, **do not** wrap, split, or shorten lines of code (such as `if` conditions, expressions, or single-line calls) to conform to PEP 8 line-length limits (e.g., 79 or 88 characters).

#### Untyped Codebase & Type Checker Guidelines
* **Incremental Typing:** Add full type annotations to all newly written functions, methods, and classes, as well as any existing functions you directly modify. Do not rewrite unrelated untyped files unless explicitly requested.
* **Gradual Checking Baseline:** When running or configuring static analysis (`pyright` or `mypy`), target Python `3.15` in standard/gradual mode so untyped legacy modules do not block checks on newly annotated code. Do not suppress type errors with `# type: ignore` unless interfacing with an untyped third-party boundary.

#### Reference Pattern Examples

Follow this exact structure when writing or modifying modules in `opencode-proxy`:

```python
import os
import json
from typing import Self, Protocol
from collections.abc import Iterable, Mapping

import httpx
from fastapi import Request

from opencode_proxy.config import Settings
from opencode_proxy.routing.upstream import UpstreamTarget

type PayloadDict = dict[str, object]


class ProxyClient(Protocol):
    def forward(self, path: str, headers: Mapping[str, str]) -> PayloadDict: ...


class RequestRouter:
    def __init__(
        self,
        targets: Iterable[UpstreamTarget],
        timeout: float = 30.0,
    ) -> None:
        self.targets: list[UpstreamTarget] = list(targets)
        self.timeout: float = timeout

    def with_timeout(self, timeout: float) -> Self:
        self.timeout = timeout
        return self

    def select_active(self, raw_headers: Mapping[str, str], allow_fallback: bool) -> list[UpstreamTarget]:
        selected: list[UpstreamTarget] = []
        for target in self.targets:
            if ((target.enabled) and ((target.weight > 0) or (allow_fallback))):
                selected.append(target)
        return selected
```

## Git & Pull Request Guardrails

- **NEVER** create, open, or merge a Pull Request (`gh pr create`, `gh pr merge`, or via API/MCP) without explicit operator approval in the current turn.
- **NEVER** reference or target `upstream` or `betri28/opencode-proxy` in any command (blocked by runtime permissions).
- **Working Branch:** Perform all development work exclusively on `main` (or feature branches branched off `main`) bound to `origin` (`raychorn/opencode-proxy`).
- **Upstream Sync:** Do not run `git fetch upstream` or touch `master`; the operator handles all upstream syncs manually.
- **Secrets:** Never read, print, or commit `.env` or `logs/requests.db`; use `.env.example` when inspecting configuration keys.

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

Architecture details (entry point, module layout, request flow, token tracking,
web dashboard) live in [`ARCHITECTURE.md`](ARCHITECTURE.md). Read it when you
need to understand how the codebase is structured.
