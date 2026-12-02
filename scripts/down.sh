#!/usr/bin/env bash
# Stops the local Docker estate.
#   scripts/down.sh          stop and remove containers; database data is kept
#   scripts/down.sh --wipe   also delete the database volumes (all users, orders and policies)
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/_local-lib.sh"
need_docker

if [[ "${1:-}" == "--wipe" ]]; then
  dc down -v
  echo "Containers and data removed."
else
  dc down
  echo "Containers removed; data kept."
fi
