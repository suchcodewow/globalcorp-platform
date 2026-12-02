#!/usr/bin/env bash
# Starts only the services and databases in Docker and stops the containerized UI, which frees
# port 8080 for scripts/ui-local.sh. Services are reachable on the host: finance :8081,
# insurance :8082, retail :8083.
#   scripts/up-backends.sh           start; builds only images that don't exist yet
#   scripts/up-backends.sh --build   rebuild every backend image first
# After changing a backend, prefer scripts/rebuild.sh <service>, which rebuilds just that one.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/_local-lib.sh"
need_docker

build=()
[[ "${1:-}" == "--build" ]] && build=(--build)

for svc in finance insurance retail; do run_schema "$svc"; done
dc up ${build[@]+"${build[@]}"} -d --no-deps globalcorp-postgres globalcorp-mysql \
  globalcorp-finance globalcorp-insurance globalcorp-retail
dc stop globalcorp-heritage >/dev/null 2>&1 || true
echo "Backends are up. Now run scripts/ui-local.sh"
