#!/usr/bin/env bash
# Scenario 1: everything in Docker (UI, services, databases). UI at http://localhost:8080.
#   scripts/up.sh           start; builds only images that don't exist yet
#   scripts/up.sh --build   rebuild every image from the sibling repos first
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/_local-lib.sh"
need_docker

build=()
[[ "${1:-}" == "--build" ]] && build=(--build)

# Liquibase is a one-shot job, so apply changesets explicitly in case the config is unchanged.
for svc in finance insurance retail; do run_schema "$svc"; done
dc up ${build[@]+"${build[@]}"} -d
echo
echo "UI:        http://localhost:8080  (any username)"
echo "Services:  finance :8081, insurance :8082, retail :8083"
