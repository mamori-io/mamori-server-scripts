#!/bin/bash
#
# Mamori LLC copyright 2026.
#
# Restart an upgraded HA app node so it can start sealed after manager init.
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../lib/harden-common.sh"

DOCKER="${DOCKER:-docker}"
CONTAINER_NAME="${CONTAINER_NAME:-mamori}"
AGENT_BIN="/opt/mamori/bin/mamori-agent"

usage() {
    cat <<'EOF'
Usage: harden-ha-node.sh [options]

Restart an upgraded HA app-node container after the manager seal exists.
The node agent holds no seal. After restart it waits for the manager to unseal
and push keys.

Options:
  -n, --name <name>   Container name (default: mamori)
  -h, --help          Show this help

Environment:
  DOCKER              Docker CLI (default: docker)
  CONTAINER_NAME      Container name (default: mamori)

Run harden-ha-manager.sh on the gateway before this script.
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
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

if ! harden_container_running "$DOCKER" "$CONTAINER_NAME"; then
    harden_die "container ${CONTAINER_NAME} is not running"
fi

if ! $DOCKER exec "$CONTAINER_NAME" test -x "$AGENT_BIN"; then
    harden_die "${AGENT_BIN} is not installed in ${CONTAINER_NAME}; HA node hardening needs the node agent"
fi

set +e
NODE_PROBE="$($DOCKER exec "$CONTAINER_NAME" timeout 2 "$AGENT_BIN" serve --mode node --dir /tmp/mamori-node-probe --sock /tmp/mamori-node-probe.sock 2>&1)"
set -e
if printf '%s' "$NODE_PROBE" | grep -qi 'not implemented'; then
    harden_die "this mamori-agent build does not implement HA node mode yet"
fi

echo "Restarting ${CONTAINER_NAME} so Hub and DM start sealed..."
$DOCKER stop "$CONTAINER_NAME"
bash "$SCRIPT_DIR/start-ha-node.sh" --name "$CONTAINER_NAME"

echo "Node restarted. Unseal the manager on the gateway to start Hub and DM."
echo "  mamori-agent unseal"
