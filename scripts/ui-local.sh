#!/usr/bin/env bash
# Scenario 2: run the UI (globalcorp-heritage) on your machine against the Docker services and
# databases, so UI changes don't need an image rebuild. UI at http://localhost:8080.
#   scripts/ui-local.sh                 start the backends if needed, then run the UI
#   scripts/ui-local.sh --skip-backends the backends are already up; just run the UI
#   scripts/ui-local.sh --stub          no Docker at all: the UI generates its own data
#   scripts/ui-local.sh --no-watch      don't watch files (combine: --stub --no-watch)
#
# Live reload: while it runs, edits under globalcorp-heritage/src/main are picked up within about
# a second. Templates and CSS refresh the open browser tab by themselves; Java changes are
# compiled, the app restarts (a few seconds, your session survives), and the tab refreshes.
# Environment overrides: PORT (default 8080), FINANCE_URL, INSURANCE_URL, RETAIL_URL.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/_local-lib.sh"

[[ -n "$HERITAGE_DIR" ]] || { echo "Expected the UI repo at $ROOT/../globalcorp-heritage" >&2; exit 1; }

mode=""; watch=1
for arg in "$@"; do
  case "$arg" in
    --no-watch) watch=0 ;;
    --stub|--skip-backends) mode="$arg" ;;
    *) echo "Unknown option $arg" >&2; exit 2 ;;
  esac
done
export THYMELEAF_CACHE=false
export GLOBALCORP_DEV_LIVERELOAD=true
export PORT="${PORT:-8080}"

if [[ "$mode" == "--stub" ]]; then
  export FINANCE_MODE=stub INSURANCE_MODE=stub RETAIL_MODE=stub
  echo "Stub mode: no Docker needed."
else
  if [[ "$mode" != "--skip-backends" ]]; then
    need_docker
    "$ROOT/scripts/up-backends.sh"
  fi
  export FINANCE_MODE=http INSURANCE_MODE=http RETAIL_MODE=http
  export FINANCE_URL="${FINANCE_URL:-http://localhost:8081}"
  export INSURANCE_URL="${INSURANCE_URL:-http://localhost:8082}"
  export RETAIL_URL="${RETAIL_URL:-http://localhost:8083}"
  echo "Using Docker services: $FINANCE_URL $INSURANCE_URL $RETAIL_URL"
fi

cd "$HERITAGE_DIR"

watch_sources() {
  local marker; marker="$(mktemp)"
  while sleep 1; do
    local java res
    java="$(find src/main/java -type f -newer "$marker" 2>/dev/null | head -1)"
    res="$(find src/main/resources -type f -newer "$marker" 2>/dev/null | head -1)"
    [[ -z "$java$res" ]] && continue
    touch "$marker"   # before building, so an edit made during the build is seen on the next pass
    if [[ -n "$java" ]]; then
      echo "[watch] Java changed ($java); compiling"
      ./mvnw -q compile 2>&1 | tail -20 || true
    else
      echo "[watch] resource changed ($res); copying"
      ./mvnw -q process-resources 2>&1 | tail -20 || true
    fi
  done
}

if [[ $watch -eq 1 ]]; then
  watch_sources &
  watcher=$!
  trap 'kill "$watcher" 2>/dev/null || true' EXIT INT TERM
  echo "Watching src/main for changes (live reload on)."
fi
./mvnw spring-boot:run
