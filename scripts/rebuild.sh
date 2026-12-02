#!/usr/bin/env bash
# Rebuilds and restarts one or more services after you change their code, applying any new
# database changesets first. Databases and their data are left alone.
#   scripts/rebuild.sh retail            one service
#   scripts/rebuild.sh retail heritage   several
#   scripts/rebuild.sh                   all four (same as: all)
# Names: finance, insurance, retail, heritage, all.
# If you run the UI locally (scripts/ui-local.sh), don't rebuild heritage: the container would
# take port 8080 back. Restart the local UI instead.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/_local-lib.sh"
need_docker

targets=("$@")
[[ ${#targets[@]} -eq 0 || "${targets[0]}" == "all" ]] && targets=(finance insurance retail heritage)

for t in "${targets[@]}"; do
  case "$t" in finance|insurance|retail|heritage) ;; *)
    echo "Unknown service '$t'. Use: finance, insurance, retail, heritage, all." >&2; exit 2 ;;
  esac
done

for t in "${targets[@]}"; do
  run_schema "$t"
  echo "==> Rebuilding $t"
  dc up --build -d --no-deps "globalcorp-$t"
done
echo "Done."
