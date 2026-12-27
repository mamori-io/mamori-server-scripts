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

# True when this all-in-one container already has agent mode and a seal.
# The check uses files on the preserved volume, so it works immediately after upgrade.
harden_aio_is_hardened() {
    local docker_cli="$1"
    local name="$2"
    local attempt
    for attempt in 1 2 3 4 5; do
        if $docker_cli exec "$name" grep -q '^mamori.agent.enabled=true' /opt/mamori/var/derby.properties 2>/dev/null; then
            if $docker_cli exec "$name" test -f /opt/mamori/var/agent/seal.json 2>/dev/null \
                || $docker_cli exec "$name" test -f /var/lib/mamori-agent/seal.json 2>/dev/null; then
                return 0
            fi
            return 1
        fi
        # Properties are readable as soon as the container accepts exec. If the
        # agent flag is absent, the server is not hardened.
        if $docker_cli exec "$name" test -r /opt/mamori/var/derby.properties 2>/dev/null; then
            return 1
        fi
        sleep 1
    done
    return 1
}

harden_print_aio_steps() {
    local media_dir="$1"
    echo ""
    echo "####### STEPS TO HARDEN #######"
    echo "This all-in-one server is running and is not hardened."
    echo "Hardening is a separate step. Run:"
    echo "  bash ${media_dir}/harden-aio.sh"
    echo "That initialises the agent, restarts the container, and unseals."
    echo "You will be prompted for the seal passphrase."
}

# After an all-in-one upgrade, print harden steps only when the server is not hardened.
harden_remind_after_aio_upgrade() {
    local docker_cli="$1"
    local name="$2"
    local media_dir="$3"
    if harden_aio_is_hardened "$docker_cli" "$name"; then
        return 0
    fi
    harden_print_aio_steps "$media_dir"
}
