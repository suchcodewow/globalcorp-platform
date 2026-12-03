#!/usr/bin/env bash
# Deploys the whole Globalcorp estate into one namespace with plain kubectl + helm (no Harness).
#
#   scripts/deploy.sh           # db mode: PostgreSQL, MySQL, Liquibase schemas, then the services
#   MODE=memory scripts/deploy.sh   # services only, in-memory storage (~0.65Gi)
#
# Service charts come from the sibling repos (../globalcorp-*) when present, otherwise from a
# shallow clone of the Harness Code repo. Images come from the project's Harness Artifact Registry
# (pkg.harness.io/.../default-globalcorp/<service>:${IMAGE_TAG:-latest}), which the Build pipelines publish.
# That registry is public. For a private one, set HAR_USERNAME (your Harness email) and HAR_TOKEN
# (a Harness PAT) and the script creates the "globalcorp-har" pull secret.
set -euo pipefail

MODE="${MODE:-db}"
NAMESPACE=globalcorp
IMAGE_TAG="${IMAGE_TAG:-latest}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="${GLOBALCORP_SRC:-$(dirname "$ROOT")}"
CACHE="${TMPDIR:-/tmp}/globalcorp-charts"
CODE_BASE="https://git.harness.io/8mh-FIIHQUapLuB6K0Cd-w/globalcorp/default"
PULL_SECRET=globalcorp-har

case "$MODE" in memory|db) ;; *) echo "MODE must be memory or db" >&2; exit 2 ;; esac
for tool in kubectl helm git; do
  command -v "$tool" >/dev/null || { echo "$tool is required" >&2; exit 1; }
done

chart_dir() { # chart_dir <service>  -> path to <repo>/chart/<service>
  local repo="globalcorp-$1"
  if [[ -d "$SRC/$repo/chart/$1" ]]; then
    echo "$SRC/$repo/chart/$1"
  else
    mkdir -p "$CACHE"
    [[ -d "$CACHE/$repo" ]] || git clone -q --depth 1 "$CODE_BASE/$repo.git" "$CACHE/$repo"
    echo "$CACHE/$repo/chart/$1"
  fi
}

echo "==> Namespace"
kubectl apply -k "$ROOT/namespace"

if [[ -n "${HAR_USERNAME:-}" && -n "${HAR_TOKEN:-}" ]]; then
  echo "==> Image pull secret ($PULL_SECRET)"
  kubectl -n "$NAMESPACE" create secret docker-registry "$PULL_SECRET" --docker-server=pkg.harness.io \
    --docker-username="$HAR_USERNAME" --docker-password="$HAR_TOKEN" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
fi
PULL_ARGS=()
kubectl -n "$NAMESPACE" get secret "$PULL_SECRET" >/dev/null 2>&1 && PULL_ARGS=(--set "imagePullSecrets[0].name=$PULL_SECRET")

if [[ "$MODE" == db ]]; then
  echo "==> Secrets"
  NAMESPACE="$NAMESPACE" "$ROOT/scripts/create-secrets.sh"

  echo "==> Databases"
  helm upgrade --install globalcorp-postgres "$ROOT/charts/globalcorp-postgres" -n "$NAMESPACE" --wait --timeout 5m
  helm upgrade --install globalcorp-mysql "$ROOT/charts/globalcorp-mysql" -n "$NAMESPACE" --wait --timeout 5m

  echo "==> Schemas (Liquibase)"
  helm upgrade --install globalcorp-schemas "$ROOT/charts/globalcorp-schemas" -n "$NAMESPACE" --wait --timeout 10m
fi

echo "==> Services ($MODE storage)"
for svc in finance insurance retail; do
  helm upgrade --install "globalcorp-$svc" "$(chart_dir "$svc")" -n "$NAMESPACE" \
    --set storage.mode="$MODE" --set image.tag="$IMAGE_TAG" "${PULL_ARGS[@]}" --wait --timeout 5m
done

echo "==> UI"
helm upgrade --install globalcorp-heritage "$(chart_dir heritage)" -n "$NAMESPACE" \
  --set image.tag="$IMAGE_TAG" "${PULL_ARGS[@]}" \
  --set services.finance.mode=http --set services.insurance.mode=http --set services.retail.mode=http \
  --wait --timeout 5m

echo
echo "Globalcorp is up. Open it with:"
echo "  kubectl -n $NAMESPACE port-forward svc/globalcorp-heritage 8080:8080   # then http://localhost:8080"
