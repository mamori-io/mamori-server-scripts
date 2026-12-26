#!/bin/bash
#
# Mamori LLC copyright 2026.
#
# Print the HA hardening order after a normal node upgrade.
#
set -euo pipefail

usage() {
    cat <<'EOF'
Usage: harden-ha.sh

Show the HA hardening order. Upgrade leaves each app node running and
unhardened. Hardening is a separate step:

  1. Postgres host:  bash harden-ha-postgres.sh --host <pg-host> --password ...
  2. Gateway:        bash harden-ha-manager.sh --pg-host <pg-host>
  3. Each app node:  bash harden-ha-node.sh
  4. Gateway:        mamori-agent serve --mode manager
                     mamori-agent unseal

All-in-one servers use media/harden-aio.sh instead.
EOF
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" || $# -eq 0 ]]; then
    usage
    exit 0
fi

echo "Unknown argument: $1" >&2
usage >&2
exit 1
