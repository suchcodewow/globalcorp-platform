#!/usr/bin/env bash
# Lints and renders every chart (including the sibling service charts when present) and checks the
# output against the Kubernetes schemas. Needs only Docker.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$(dirname "$ROOT")"
HELM_IMAGE="${HELM_IMAGE:-alpine/helm:4.3.2}"
KUBECONFORM_IMAGE="${KUBECONFORM_IMAGE:-ghcr.io/yannh/kubeconform:v0.8.0}"
OUT="$ROOT/build/rendered"
rm -rf "$OUT" && mkdir -p "$OUT"

helm() { docker run --rm -v "$SRC:$SRC" -w "$ROOT" "$HELM_IMAGE" "$@"; }

render() { # render <name> <chart dir> [helm args...]
  local name="$1" dir="$2"; shift 2
  helm lint "$dir" "$@" >/dev/null
  helm template "$name" "$dir" -n globalcorp "$@" > "$OUT/$name.yaml"
  echo "ok  $name"
}

render globalcorp-postgres "$ROOT/charts/globalcorp-postgres"
render globalcorp-postgres-ephemeral "$ROOT/charts/globalcorp-postgres" --set persistence.enabled=false
render globalcorp-mysql "$ROOT/charts/globalcorp-mysql"
render globalcorp-schemas "$ROOT/charts/globalcorp-schemas"
for svc in finance insurance retail; do
  if [[ -d "$SRC/globalcorp-$svc/chart/$svc" ]]; then
    render "globalcorp-$svc" "$SRC/globalcorp-$svc/chart/$svc" --set storage.mode=db
  fi
done
if [[ -d "$SRC/globalcorp-heritage/chart/heritage" ]]; then
  render globalcorp-heritage "$SRC/globalcorp-heritage/chart/heritage" --set services.retail.mode=http
fi
cp "$ROOT"/namespace/*.yaml "$OUT/"
rm -f "$OUT/kustomization.yaml"

docker run --rm -v "$OUT:/rendered:ro" "$KUBECONFORM_IMAGE" -strict -summary /rendered
