#!/usr/bin/env bash
#
# proxysetup.sh — build the .venv for opencode-proxy
#
# Usage:
#   ./proxysetup.sh          Create .venv (if missing) and install requirements
#   ./proxysetup.sh --force  Recreate .venv from scratch, then install requirements

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VENV_DIR="$SCRIPT_DIR/.venv"
REQUIREMENTS="$SCRIPT_DIR/requirements.txt"

FORCE=false
if [[ "${1:-}" == "--force" ]]; then
    FORCE=true
fi

if [[ ! -f "$REQUIREMENTS" ]]; then
    echo "ERROR: $REQUIREMENTS not found"
    exit 1
fi

# Load PYTHON_VERSION from .env if present (bash-side config; the Python app
# also reads .env for its own keys — they don't overlap). Real environment
# variables take precedence over .env values.
if [[ -f "$SCRIPT_DIR/.env" ]]; then
    while IFS='=' read -r key value; do
        key="${key%%[[:space:]]*}"
        case "$key" in
            PYTHON_VERSION)
                value="${value%%#*}"
                value="${value%"${value##*[![:space:]]}"}"
                [[ -z "${!key:-}" ]] && export "$key=$value"
                ;;
        esac
    done <"$SCRIPT_DIR/.env"
fi

# Require the configured Python version (default: 3.15)
REQUIRED_VERSION="${PYTHON_VERSION:-3.15}"

PY=""
for candidate in "python$REQUIRED_VERSION" python3 python; do
    if command -v "$candidate" >/dev/null 2>&1 && [[ "$("$candidate" --version 2>&1)" == "Python $REQUIRED_VERSION"* ]]; then
        PY="$candidate"
        break
    fi
done

if [[ -z "$PY" ]]; then
    echo "ERROR: no Python $REQUIRED_VERSION interpreter found on PATH (looked for python$REQUIRED_VERSION, python3, python)"
    exit 1
fi

if [[ "$FORCE" == true && -d "$VENV_DIR" ]]; then
    echo "Removing existing $VENV_DIR (--force)..."
    rm -rf "$VENV_DIR"
fi

if [[ -x "$VENV_DIR/bin/python" ]]; then
    # Safety net: if the existing venv is not the required Python version, rebuild it
    VENV_VERSION="$("$VENV_DIR/bin/python" --version 2>&1)"
    if [[ "$VENV_VERSION" != "Python $REQUIRED_VERSION"* ]]; then
        echo "Existing .venv uses $VENV_VERSION — rebuilding with Python $REQUIRED_VERSION..."
        rm -rf "$VENV_DIR"
    fi
fi

if [[ -x "$VENV_DIR/bin/python" ]]; then
    echo ".venv already exists — installing/updating requirements..."
else
    echo "Creating virtualenv at $VENV_DIR using $PY ($("$PY" --version 2>&1))..."
    "$PY" -m venv "$VENV_DIR"
fi

echo "Installing dependencies from requirements.txt..."
"$VENV_DIR/bin/pip" install --upgrade pip >/dev/null
"$VENV_DIR/bin/pip" install -r "$REQUIREMENTS"

echo ""
echo "Setup complete. Start the proxy with: ./proxyctl.sh start"