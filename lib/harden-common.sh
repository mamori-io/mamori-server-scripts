# Shared helpers for Mamori hardening scripts.
# shellcheck shell=bash

harden_die() {
    echo "ERROR: $*" >&2
    exit 1
}

harden_need_cmd() {
    command -v "$1" >/dev/null 2>&1 || harden_die "required command not found: $1"
}

harden_container_running() {
    local docker_cli="$1"
    local name="$2"
    $docker_cli inspect -f '{{.State.Running}}' "$name" 2>/dev/null | grep -qx true
}

harden_wait_until() {
    local timeout="$1"
    local label="$2"
    shift 2
    local elapsed=0
    while (( elapsed < timeout )); do
        if "$@"; then
            return 0
        fi
        sleep 2
        elapsed=$((elapsed + 2))
    done
    harden_die "timed out waiting for ${label} (${timeout}s)"
}

harden_agent_status_json() {
    local docker_cli="$1"
    local name="$2"
    $docker_cli exec "$name" /opt/mamori/bin/mamori-agent status --json 2>/dev/null || true
}

harden_agent_state() {
    local json="$1"
    # The first "state" is the agent. Later ones are per-service (hub, dm, ...).
    printf '%s' "$json" | grep -o '"state":"[^"]*"' | head -n1 | sed 's/"state":"//;s/"$//'
}
