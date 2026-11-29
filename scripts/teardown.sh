#!/usr/bin/env bash
# Removes every Globalcorp release. KEEP_DATA=1 keeps the database volumes and password Secrets.
set -euo pipefail
NAMESPACE=globalcorp

for release in globalcorp-heritage globalcorp-finance globalcorp-insurance globalcorp-retail \
               globalcorp-schemas globalcorp-mysql globalcorp-postgres; do
  helm uninstall "$release" -n "$NAMESPACE" 2>/dev/null && echo "uninstalled $release" || true
done
kubectl -n "$NAMESPACE" delete job -l app.kubernetes.io/component=schema --ignore-not-found

if [[ "${KEEP_DATA:-0}" != 1 ]]; then
  kubectl -n "$NAMESPACE" delete pvc -l app.kubernetes.io/name=globalcorp-postgres --ignore-not-found
  kubectl -n "$NAMESPACE" delete pvc -l app.kubernetes.io/name=globalcorp-mysql --ignore-not-found
  kubectl -n "$NAMESPACE" delete secret -l app.kubernetes.io/part-of=globalcorp --ignore-not-found
fi
