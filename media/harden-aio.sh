#!/bin/bash
#
# Mamori LLC copyright 2026.
#
# Harden a running all-in-one Mamori server after a normal upgrade.
# Upgrade leaves Hub, DM, and Postgres up and unhardened. This script:
#   1. runs mamori-agent init on the live container
#   2. docker stop / docker start so the next boot is sealed
#   3. unseals the agent and waits until Hub and DM are ready
#
set -euo pipefail

echo "Hardening script starting $(date -u +%Y-%m-%dT%H:%M:%SZ)"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../lib/harden-common.sh"

DOCKER="${DOCKER:-sudo docker}"
CONTAINER_NAME="${CONTAINER_NAME:-mamori}"
AGENT_BIN="/opt/mamori/bin/mamori-agent"
SEAL_DIR="/opt/mamori/var/agent"
PROPS_FILE="/opt/mamori/var/derby.properties"
WAIT_SECONDS="${WAIT_SECONDS:-300}"
DRY_RUN=0
YES=0
PASSPHRASE_FILE=""

usage() {
    cat <<'EOF'
Usage: harden-aio.sh [options]

Harden a running Mamori all-in-one server after upgrade-file.sh or
upgrade-dockerhub.sh. The upgrade itself does not initialise the agent.

The server stays up for init. This script then restarts the container and
unseals. You will be prompted for the seal passphrase.

Options:
  --dry-run                 Show the init plan and stop
  --yes                     Delete stray derby.properties copies without asking
  --passphrase-file <path>  Read the passphrase from a mode 0600 file
  -n, --name <name>         Container name (default: mamori)
  -h, --help                Show this help

Environment:
  DOCKER           Docker CLI (default: sudo docker)
  CONTAINER_NAME   Container name (default: mamori)
  WAIT_SECONDS     Seconds to wait for sealed start and unseal (default: 300)

Typical order:
  bash upgrade-file.sh          # or upgrade-dockerhub.sh
  bash harden-aio.sh
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --dry-run)
            DRY_RUN=1
            shift
            ;;
        --yes)
            YES=1
            shift
            ;;
        --passphrase-file)
            shift
            PASSPHRASE_FILE="${1:-}"
            [[ -n "$PASSPHRASE_FILE" ]] || harden_die "missing value for --passphrase-file"
            shift
            ;;
        -n|--name)
            shift
            CONTAINER_NAME="${1:-}"
            [[ -n "$CONTAINER_NAME" ]] || harden_die "missing value for --name"
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            harden_die "unexpected argument: $1"
            ;;
    esac
done

harden_need_cmd docker
if [[ "$DOCKER" == "sudo docker" ]]; then
    harden_need_cmd sudo
fi

if ! harden_container_running "$DOCKER" "$CONTAINER_NAME"; then
    harden_die "container ${CONTAINER_NAME} is not running; start it after upgrade, then harden"
fi

$DOCKER exec "$CONTAINER_NAME" test -x "$AGENT_BIN" \
    || harden_die "${AGENT_BIN} is not installed in ${CONTAINER_NAME}"

agent_enabled() {
    $DOCKER exec "$CONTAINER_NAME" grep -q '^mamori.agent.enabled=true' "$PROPS_FILE" 2>/dev/null
}

seal_present() {
    $DOCKER exec "$CONTAINER_NAME" test -f "${SEAL_DIR}/seal.json"
}

agent_ready_or_sealed() {
    local state
    state="$(harden_agent_state "$(harden_agent_status_json "$DOCKER" "$CONTAINER_NAME")")"
    [[ "$state" == "SEALED" || "$state" == "sealed" || "$state" == "READY" || "$state" == "ready" ]]
}

agent_unsealed() {
    local state
    state="$(harden_agent_state "$(harden_agent_status_json "$DOCKER" "$CONTAINER_NAME")")"
    # The agent reports UNSEALED after a successful unseal. READY is the per-service state.
    [[ "$state" == "UNSEALED" || "$state" == "unsealed" || "$state" == "READY" || "$state" == "ready" ]]
}

hub_sealed_or_ready() {
    $DOCKER exec "$CONTAINER_NAME" "$AGENT_BIN" status 2>/dev/null \
        | awk '$1 == "hub" && ($2 == "SEALED" || $2 == "sealed" || $2 == "READY" || $2 == "ready") { found = 1 } END { exit !found }'
}

seal_readable_by_agent() {
    $DOCKER exec -u mamoriagent "$CONTAINER_NAME" test -r "${SEAL_DIR}/seal.json" \
        && $DOCKER exec -u mamoriagent "$CONTAINER_NAME" test -r "${SEAL_DIR}/secrets.enc"
}

ensure_seal_readable() {
    if seal_readable_by_agent; then
        return 0
    fi
    echo "Seal files are not readable by mamoriagent after restart; repairing permissions..."
    $DOCKER exec "$CONTAINER_NAME" ls -la "$SEAL_DIR" || true
    $DOCKER exec "$CONTAINER_NAME" "$AGENT_BIN" init --fix-modes --mode aio --dir "$SEAL_DIR" --props "$PROPS_FILE"
    if ! seal_readable_by_agent; then
        $DOCKER exec "$CONTAINER_NAME" ls -la "$SEAL_DIR" || true
        harden_die "mamoriagent still cannot read ${SEAL_DIR}/seal.json after repairing permissions"
    fi
}

# Hub and DM are up when mamori-agent reports both READY.
# The all-in-one image has no /etc/service/health-check.
health_ok() {
    local status
    status="$($DOCKER exec "$CONTAINER_NAME" "$AGENT_BIN" status 2>/dev/null)" || return 1
    printf '%s\n' "$status" | awk '
        $1 == "hub" && ($2 == "READY" || $2 == "ready") { hub = 1 }
        $1 == "dm" && ($2 == "READY" || $2 == "ready") { dm = 1 }
        END { exit !(hub && dm) }
    '
}

CONTAINER_PASS_FILE=""
cleanup_pass_file() {
    if [[ -n "$CONTAINER_PASS_FILE" ]]; then
        $DOCKER exec "$CONTAINER_NAME" rm -f "$CONTAINER_PASS_FILE" >/dev/null 2>&1 || true
    fi
}
trap cleanup_pass_file EXIT

if [[ -n "$PASSPHRASE_FILE" ]]; then
    [[ -f "$PASSPHRASE_FILE" ]] || harden_die "passphrase file not found: ${PASSPHRASE_FILE}"
    CONTAINER_PASS_FILE="/run/mamori/agent/harden.pass"
    $DOCKER exec "$CONTAINER_NAME" mkdir -p /run/mamori/agent
    $DOCKER cp "$PASSPHRASE_FILE" "${CONTAINER_NAME}:${CONTAINER_PASS_FILE}"
    $DOCKER exec "$CONTAINER_NAME" chmod 0600 "$CONTAINER_PASS_FILE"
fi

INIT_ARGS=(init --mode aio --dir "$SEAL_DIR" --props "$PROPS_FILE")
if [[ "$YES" -eq 1 ]]; then
    INIT_ARGS+=(--yes)
fi
if [[ -n "$CONTAINER_PASS_FILE" ]]; then
    INIT_ARGS+=(--passphrase-file "$CONTAINER_PASS_FILE")
fi

UNSEAL_ARGS=(unseal)
if [[ -n "$CONTAINER_PASS_FILE" ]]; then
    UNSEAL_ARGS+=(--passphrase-file "$CONTAINER_PASS_FILE")
fi

if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "Dry run: init plan for ${CONTAINER_NAME}"
    $DOCKER exec -i "$CONTAINER_NAME" "$AGENT_BIN" "${INIT_ARGS[@]}" --dry-run
    echo "Dry run: would then docker stop / docker start ${CONTAINER_NAME} and unseal."
    exit 0
fi

if [[ -z "$PASSPHRASE_FILE" && ! -t 0 ]]; then
    harden_die "hardening needs a terminal for the passphrase prompt, or --passphrase-file"
fi

if seal_present && agent_enabled && agent_unsealed && health_ok; then
    echo "${CONTAINER_NAME} is already hardened."
    $DOCKER exec "$CONTAINER_NAME" "$AGENT_BIN" status
    exit 0
fi

if seal_present && agent_enabled; then
    echo "Seal already exists in ${CONTAINER_NAME}."
else
    echo "Initialising the agent on the running ${CONTAINER_NAME} container..."
    if [[ -n "$PASSPHRASE_FILE" ]]; then
        $DOCKER exec -i "$CONTAINER_NAME" "$AGENT_BIN" "${INIT_ARGS[@]}"
    else
        $DOCKER exec -it "$CONTAINER_NAME" "$AGENT_BIN" "${INIT_ARGS[@]}"
    fi
    $DOCKER exec "$CONTAINER_NAME" chown -R mamoriagent:mamoriagent "$SEAL_DIR"
    $DOCKER exec "$CONTAINER_NAME" chmod 0750 "$SEAL_DIR"
    $DOCKER exec "$CONTAINER_NAME" chmod 0600 "${SEAL_DIR}/seal.json" "${SEAL_DIR}/secrets.enc"
fi

echo "Restarting ${CONTAINER_NAME} so Hub and DM start sealed..."
$DOCKER stop "$CONTAINER_NAME"
$DOCKER start "$CONTAINER_NAME"

echo "Waiting for the agent to start sealed..."
harden_wait_until "$WAIT_SECONDS" "sealed agent" agent_ready_or_sealed

echo "Waiting for Hub to start sealed..."
harden_wait_until "$WAIT_SECONDS" "sealed Hub" hub_sealed_or_ready

ensure_seal_readable

if agent_unsealed; then
    echo "Agent is already unsealed."
else
    echo "Unsealing ${CONTAINER_NAME}..."
    if [[ -n "$PASSPHRASE_FILE" ]]; then
        if ! $DOCKER exec -i "$CONTAINER_NAME" "$AGENT_BIN" "${UNSEAL_ARGS[@]}"; then
            harden_die "unseal failed. The agent is still sealed. Check the error above; a permission error means mamoriagent cannot read ${SEAL_DIR}/seal.json. A wrong-passphrase error means the typed passphrase did not open the seal."
        fi
    else
        if ! $DOCKER exec -it "$CONTAINER_NAME" "$AGENT_BIN" "${UNSEAL_ARGS[@]}"; then
            harden_die "unseal failed. The agent is still sealed. Check the error above; a permission error means mamoriagent cannot read ${SEAL_DIR}/seal.json. A wrong-passphrase error means the typed passphrase did not open the seal."
        fi
    fi
fi

echo "Waiting for Hub and DM after unseal..."
harden_wait_until "$WAIT_SECONDS" "Hub and DM health" health_ok

$DOCKER exec "$CONTAINER_NAME" "$AGENT_BIN" status
echo "Mamori all-in-one is hardened."
