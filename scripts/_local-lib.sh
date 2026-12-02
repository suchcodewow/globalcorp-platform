# Shared by the local (Docker Compose) scripts. Source it; do not run it.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HERITAGE_DIR="$(cd "$ROOT/../globalcorp-heritage" 2>/dev/null && pwd || true)"

dc() { docker compose -f "$ROOT/docker-compose.yml" "$@"; }

need_docker() {
  docker info >/dev/null 2>&1 || { echo "Docker is not running. Start Docker Desktop and try again." >&2; exit 1; }
}

# Services with a database schema: their Liquibase job must run before the service starts.
schema_job_for() {
  case "$1" in
    finance|insurance|retail) echo "schema-$1" ;;
    *) echo "" ;;
  esac
}

# Applies any new changesets. `run` starts the database first and waits until it is healthy.
run_schema() {
  local job; job="$(schema_job_for "$1")"
  [[ -n "$job" ]] || return 0
  echo "==> Applying $1 schema changes ($job)"
  dc run --rm "$job"
}
