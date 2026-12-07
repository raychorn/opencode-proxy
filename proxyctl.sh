#!/usr/bin/env bash
#
# proxyctl.sh — control script for the opencode-proxy server
#
# Usage:
#   ./proxyctl.sh setup     Build the .venv and install dependencies (delegates to proxysetup.sh)
#   ./proxyctl.sh env       Run the interactive .env setup wizard (proxyenv.sh)
#   ./proxyctl.sh start     Start the proxy (API + web dashboard) in the background
#   ./proxyctl.sh stop      Stop the proxy gracefully
#   ./proxyctl.sh restart   Stop then start
#   ./proxyctl.sh status    Show whether the proxy is running and ports are listening
#   ./proxyctl.sh logs      Tail the proxy log output (Ctrl-C to exit)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PID_FILE="$SCRIPT_DIR/logs/proxy.pid"
LOG_FILE="$SCRIPT_DIR/logs/proxy.out"

mkdir -p "$SCRIPT_DIR/logs"

# Load runtime config from .env (shared with the Python app). The Python side
# reads .env itself via config/settings.py; bash only needs the port numbers.
# Real environment variables take precedence over .env values.
if [[ -f "$SCRIPT_DIR/.env" ]]; then
    while IFS='=' read -r key value; do
        key="${key%%[[:space:]]*}"
        case "$key" in
            OPENCODE_PORT|OPENCODE_WEB_PORT)
                value="${value%%#*}"
                value="${value%"${value##*[![:space:]]}"}"
                [[ -z "${!key:-}" ]] && export "$key=$value"
                ;;
        esac
    done <"$SCRIPT_DIR/.env"
fi

API_PORT="${OPENCODE_PORT:-4000}"
WEB_PORT="${OPENCODE_WEB_PORT:-8082}"
STARTUP_TIMEOUT="${PROXYCTL_STARTUP_TIMEOUT:-10}"  # seconds to wait for /health
PYTHON="$SCRIPT_DIR/.venv/bin/python"

_is_running() {
    [[ -f "$PID_FILE" ]] && kill -0 "$(cat "$PID_FILE")" 2>/dev/null
}

_port_listening() {
    (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null && exec 3>&- && return 0 || return 1
}

_wait_for_health() {
    local deadline=$((SECONDS + STARTUP_TIMEOUT))
    while (( SECONDS < deadline )); do
        if curl -sf "http://localhost:$API_PORT/health" >/dev/null 2>&1; then
            return 0
        fi
        sleep 0.5
    done
    return 1
}

cmd_setup() {
    local setup_script="$SCRIPT_DIR/proxysetup.sh"
    if [[ ! -x "$setup_script" ]]; then
        echo "ERROR: $setup_script not found or not executable"
        return 1
    fi
    "$setup_script" "${@:2}"
}

cmd_env() {
    local env_script="$SCRIPT_DIR/proxyenv.sh"
    if [[ ! -x "$env_script" ]]; then
        echo "ERROR: $env_script not found or not executable"
        return 1
    fi
    "$env_script"
}

cmd_start() {
    if _is_running; then
        echo "proxy already running (PID $(cat "$PID_FILE"))"
        return 0
    fi

    if [[ ! -f "$SCRIPT_DIR/.env" ]]; then
        echo ".env not found — launching the .env setup wizard..."
        if ! cmd_env; then
            echo "ERROR: .env setup did not complete. Retry with './proxyctl.sh env'."
            return 1
        fi
    fi

    if [[ ! -x "$PYTHON" ]]; then
        echo ".venv not found — running setup first..."
        if ! cmd_setup; then
            echo "ERROR: automatic setup failed. Fix the issue and retry './proxyctl.sh start'."
            return 1
        fi
    fi

    echo "Starting opencode-proxy..."
    nohup "$PYTHON" "$SCRIPT_DIR/opencode.py" >>"$LOG_FILE" 2>&1 &
    local pid=$!
    echo "$pid" >"$PID_FILE"

    if _wait_for_health; then
        echo "proxy started (PID $pid)"
        echo "  API: http://localhost:$API_PORT"
        echo "  Web: http://localhost:$WEB_PORT"
    else
        echo "WARNING: proxy process started (PID $pid) but /health did not respond within ${STARTUP_TIMEOUT}s"
        echo "  Check logs: $LOG_FILE"
    fi
}

cmd_stop() {
    if ! _is_running; then
        echo "proxy is not running"
        rm -f "$PID_FILE"
        return 0
    fi

    local pid
    pid=$(cat "$PID_FILE")
    echo "Stopping proxy (PID $pid)..."

    # Graceful shutdown: SIGTERM triggers the lifespan handler (closes httpx client, checkpoints SQLite WAL)
    kill -TERM "$pid" 2>/dev/null || true

    local deadline=$((SECONDS + 5))
    while (( SECONDS < deadline )); do
        if ! kill -0 "$pid" 2>/dev/null; then
            echo "proxy stopped"
            rm -f "$PID_FILE"
            return 0
        fi
        sleep 0.5
    done

    echo "Process did not exit gracefully, sending SIGKILL..."
    kill -KILL "$pid" 2>/dev/null || true
    sleep 0.5
    rm -f "$PID_FILE"
    echo "proxy killed"
}

cmd_status() {
    if _is_running; then
        local pid
        pid=$(cat "$PID_FILE")
        echo "proxy running (PID $pid)"
    else
        echo "proxy not running"
        rm -f "$PID_FILE" 2>/dev/null || true
        return 1
    fi

    if _port_listening "$API_PORT"; then
        echo "  API port $API_PORT: listening"
    else
        echo "  API port $API_PORT: NOT listening"
    fi

    if _port_listening "$WEB_PORT"; then
        echo "  Web port $WEB_PORT: listening"
    else
        echo "  Web port $WEB_PORT: NOT listening"
    fi

    if curl -sf "http://localhost:$API_PORT/health" >/dev/null 2>&1; then
        echo "  /health: OK"
    else
        echo "  /health: NOT responding"
    fi
}

cmd_logs() {
    if [[ ! -f "$LOG_FILE" ]]; then
        echo "No log file found at $LOG_FILE"
        return 1
    fi
    tail -f "$LOG_FILE"
}

case "${1:-}" in
    setup)   cmd_setup "$@" ;;
    env)     cmd_env ;;
    start)   cmd_start ;;
    stop)    cmd_stop ;;
    restart) cmd_stop; cmd_start ;;
    status)  cmd_status ;;
    logs)    cmd_logs ;;
    *)
        echo "Usage: $0 {setup|env|start|stop|restart|status|logs}"
        exit 1
        ;;
esac
