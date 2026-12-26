#!/bin/bash
#
# Mamori LLC copyright 2026.
#
# Harden the HA manager (gateway) after the app nodes have been upgraded.
# Creates the manager seal, then the operator unseals after the nodes restart.
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../lib/harden-common.sh"

AGENT_BIN="${AGENT_BIN:-/opt/mamori/bin/mamori-agent}"
SEAL_DIR="${SEAL_DIR:-/var/lib/mamori-agent}"
PROPS_FILE="${PROPS_FILE:-}"
PG_HOST="${PG_HOST:-}"
PG_PORT="${PG_PORT:-5432}"
PG_USER="${PG_USER:-postgres}"
DRY_RUN=0
YES=0
PASSPHRASE_FILE=""

usage() {
    cat <<'EOF'
Usage: harden-ha-manager.sh --pg-host <host> [options]

Initialise the HA manager seal on the gateway after a normal HA upgrade.
Run harden-ha-postgres.sh first. After this script, restart every app node
with harden-ha-node.sh, then unseal the manager.

Options:
  --pg-host <host>          Shared Postgres host (or PG_HOST)
  --pg-port <port>          Shared Postgres port (default: 5432)
  --pg-user <user>          Superuser name (default: postgres)
  --props <file>            derby.properties copied from a node, if needed
  --dir <dir>               Seal directory (default: /var/lib/mamori-agent)
  --dry-run                 Show the init plan and stop
  --yes                     Delete stray copies without asking
  --passphrase-file <path>  Read the passphrase from a mode 0600 file
  -h, --help                Show this help

Environment:
  PGPASSWORD                Superuser password for manager init (not stored)
  AGENT_BIN                 mamori-agent binary
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --pg-host)
            shift
            PG_HOST="${1:-}"
            [[ -n "$PG_HOST" ]] || harden_die "missing value for --pg-host"
            shift
            ;;
        --pg-port)
            shift
            PG_PORT="${1:-}"
            [[ -n "$PG_PORT" ]] || harden_die "missing value for --pg-port"
            shift
            ;;
        --pg-user)
            shift
            PG_USER="${1:-}"
            [[ -n "$PG_USER" ]] || harden_die "missing value for --pg-user"
            shift
            ;;
        --props)
            shift
            PROPS_FILE="${1:-}"
            [[ -n "$PROPS_FILE" ]] || harden_die "missing value for --props"
            shift
            ;;
        --dir)
            shift
            SEAL_DIR="${1:-}"
            [[ -n "$SEAL_DIR" ]] || harden_die "missing value for --dir"
            shift
            ;;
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
        -h|--help)
            usage
            exit 0
            ;;
        *)
            harden_die "unexpected argument: $1"
            ;;
    esac
done

[[ -n "$PG_HOST" ]] || harden_die "--pg-host is required"
[[ -x "$AGENT_BIN" ]] || harden_die "${AGENT_BIN} is not installed on this gateway"

if ! "$AGENT_BIN" init --help >/dev/null 2>&1; then
    harden_die "${AGENT_BIN} does not support init"
fi

INIT_ARGS=(init --mode manager --dir "$SEAL_DIR" --pg-conn "host=${PG_HOST} port=${PG_PORT} user=${PG_USER} dbname=postgres")
if [[ -n "$PROPS_FILE" ]]; then
    INIT_ARGS+=(--props "$PROPS_FILE")
fi
if [[ "$YES" -eq 1 ]]; then
    INIT_ARGS+=(--yes)
fi
if [[ -n "$PASSPHRASE_FILE" ]]; then
    INIT_ARGS+=(--passphrase-file "$PASSPHRASE_FILE")
fi

if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "Dry run: manager init plan"
    "$AGENT_BIN" "${INIT_ARGS[@]}" --dry-run
    exit 0
fi

if [[ -z "${PGPASSWORD:-}" ]]; then
    harden_die "set PGPASSWORD to the Postgres superuser password for manager init"
fi
if [[ -z "$PASSPHRASE_FILE" && ! -t 0 ]]; then
    harden_die "hardening needs a terminal for the passphrase prompt, or --passphrase-file"
fi

if [[ -f "${SEAL_DIR}/seal.json" ]]; then
    echo "Manager seal already exists in ${SEAL_DIR}."
else
    echo "Initialising the HA manager seal..."
    "$AGENT_BIN" "${INIT_ARGS[@]}"
fi

echo "Manager seal is ready."
echo "Next:"
echo "  1. On each app node: bash harden-ha-node.sh"
echo "  2. On this gateway:  ${AGENT_BIN} serve --mode manager --dir ${SEAL_DIR}"
echo "  3. On this gateway:  ${AGENT_BIN} unseal"
echo "Node mode and manager-to-node push must be available in mamori-agent before unseal can start the nodes."
