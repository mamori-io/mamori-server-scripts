#!/bin/bash
#
# Mamori LLC copyright 2026.
#
# Preflight the shared HA Postgres host before manager hardening.
# Manager init creates mamori_app and transfers ownership; this script
# only checks that the cluster databases are present and reachable.
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../lib/harden-common.sh"

usage() {
    cat <<'EOF'
Usage: harden-ha-postgres.sh [check-ha-postgres.sh options]

Check the shared HA Postgres host before running harden-ha-manager.sh.
This does not create the seal. Manager init performs the database role change.

Pass the same connection flags used by check-ha-postgres.sh:
  --host --port --user --password
  or -n / --container for docker exec

Typical HA harden order:
  1. On the Postgres host:  bash harden-ha-postgres.sh --host ... --password ...
  2. On the gateway:        bash harden-ha-manager.sh --pg-host ... 
  3. On each app node:      bash harden-ha-node.sh
  4. On the gateway:        mamori-agent unseal
EOF
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
    usage
    exit 0
fi

echo "Checking shared HA Postgres before manager hardening..."
bash "$SCRIPT_DIR/check-ha-postgres.sh" "$@"
echo "Postgres is ready for HA manager init."
echo "Next: bash harden-ha-manager.sh on the gateway."
