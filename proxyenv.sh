#!/usr/bin/env bash
#
# proxyenv.sh — interactive .env setup wizard for opencode-proxy
#
# Walks the user through filling in real values for each key in .env,
# using .env.example as the template. Existing .env values are shown as
# defaults so re-running is safe (the API key is never echoed; leaving
# it blank keeps the current value).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_PATH="$SCRIPT_DIR/.env"
EXAMPLE_PATH="$SCRIPT_DIR/.env.example"

if [[ ! -f "$EXAMPLE_PATH" ]]; then
    echo "ERROR: $EXAMPLE_PATH not found"
    exit 1
fi

# Read an existing KEY=VALUE .env file into associative array EXISTING
declare -A EXISTING=()
if [[ -f "$ENV_PATH" ]]; then
    while IFS='=' read -r key value; do
        key="${key%%[[:space:]]*}"
        [[ "$key" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
        value="${value%%#*}"
        value="${value%"${value##*[![:space:]]}"}"
        EXISTING["$key"]="$value"
    done <"$ENV_PATH"
fi

# Ordered key list: template keys first, then any extras only in .env
KEYS=()
while IFS='=' read -r key _; do
    key="${key%%[[:space:]]*}"
    [[ "$key" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
    KEYS+=("$key")
done <"$EXAMPLE_PATH"
for key in "${!EXISTING[@]}"; do
    found=false
    for k in "${KEYS[@]}"; do
        [[ "$k" == "$key" ]] && found=true && break
    done
    $found || KEYS+=("$key")
done

# Per-key help text (mirrors .env.example comments)
help_for() {
    case "$1" in
        OPENCODE_PROXY)            echo "Optional. Upstream proxy, e.g. http://proxy.example.com:port. Blank = direct connection." ;;
        OPENCODE_API_KEY)          echo "Required. API key for the opencode.ai service." ;;
        OPUS_MAP_MODEL)            echo "Model that 'opus' requests are mapped to." ;;
        SONNET_MAP_MODEL)          echo "Model that 'sonnet' requests are mapped to." ;;
        HAIKU_MAP_MODEL)           echo "Model that 'haiku' requests are mapped to." ;;
        OPENCODE_HOST)             echo "Optional. Server bind address (default 0.0.0.0)." ;;
        OPENCODE_PORT)             echo "Optional. Proxy API port (default 4000)." ;;
        OPENCODE_WEB_PORT)         echo "Optional. Dashboard port (default 8082)." ;;
        PYTHON_VERSION)            echo "Optional. Python version used to build .venv (default 3.15)." ;;
        PROXYCTL_STARTUP_TIMEOUT)  echo "Optional. Seconds proxyctl.sh waits for /health (default 10)." ;;
        *)                         echo "" ;;
    esac
}

is_secret() { [[ "$1" == "OPENCODE_API_KEY" ]]; }
is_required() { [[ "$1" == "OPENCODE_API_KEY" ]]; }

echo "opencode-proxy — .env setup"
echo "Template: $EXAMPLE_PATH"
if [[ -f "$ENV_PATH" ]]; then
    echo "Existing .env found — current values shown as defaults."
    echo "The API key is never displayed; press Enter to keep it."
fi
echo ""

declare -A VALUES=()
for key in "${KEYS[@]}"; do
    help_text="$(help_for "$key")"
    required_marker=""
    is_required "$key" && required_marker=" [required]"

    if is_secret "$key"; then
        # Never echo secrets; blank input keeps the existing value
        if [[ -n "${EXISTING[$key]:-}" ]]; then
            prompt="$key$required_marker (set — press Enter to keep)"
        else
            prompt="$key$required_marker"
        fi
    else
        default="${EXISTING[$key]:-}"
        prompt="$key$required_marker"
        [[ -n "$default" ]] && prompt="$prompt [$default]"
    fi

    if [[ -n "$help_text" ]]; then
        echo "  $help_text"
    fi

    while true; do
        # Prefer /dev/tty (so piped stdin doesn't break the wizard); fall back to stdin
        if (exec 3</dev/tty) 2>/dev/null; then
            tty_ok=true
        else
            tty_ok=false
        fi
        if is_secret "$key"; then
            if [[ "$tty_ok" == true ]]; then
                IFS= read -r -s -p "$prompt: " value <&3 2>/dev/null || value=""
            else
                IFS= read -r -s -p "$prompt: " value || value=""
            fi
            echo >&2
        else
            if [[ "$tty_ok" == true ]]; then
                IFS= read -r -p "$prompt: " value <&3 2>/dev/null || value=""
            else
                IFS= read -r -p "$prompt: " value || value=""
            fi
        fi
        value="${value%"${value##*[![:space:]]}"}"  # trim trailing whitespace

        if [[ -z "$value" ]]; then
            value="${EXISTING[$key]:-}"
        fi

        if is_required "$key"; then
            if [[ -z "$value" ]]; then
                echo "  $key is required — enter a value (or Ctrl-C to abort)."
                continue
            fi
        fi
        VALUES["$key"]="$value"
        break
    done
done

# Write .env from the template structure, substituting collected values
{
    echo "# OpenCode Configuration"
    echo ""
    for key in "${KEYS[@]}"; do
        help_text="$(help_for "$key")"
        [[ -n "$help_text" ]] && echo "# $help_text"
        echo "$key=${VALUES[$key]}"
        echo ""
    done
} >"$ENV_PATH"

echo ""
echo "Saved ${#KEYS[@]} keys to $ENV_PATH"
echo "Start the proxy with: ./proxyctl.sh start"