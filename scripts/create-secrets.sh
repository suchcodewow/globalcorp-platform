#!/usr/bin/env bash
# Creates the database password Secrets in the globalcorp namespace, with random passwords.
# Idempotent: existing Secrets are left alone, so passwords never change under a running database.
# Passwords are never printed. Read one with:
#   kubectl -n globalcorp get secret globalcorp-retail-db -o jsonpath='{.data.password}' | base64 -d
set -euo pipefail

NAMESPACE="${NAMESPACE:-globalcorp}"
SECRETS=(
  globalcorp-postgres-admin   # PostgreSQL superuser
  globalcorp-mysql-root       # MySQL root
  globalcorp-finance-db       # finance login (MySQL)
  globalcorp-insurance-db     # insurance login (PostgreSQL)
  globalcorp-retail-db        # retail login (PostgreSQL)
)

for name in "${SECRETS[@]}"; do
  if kubectl -n "$NAMESPACE" get secret "$name" >/dev/null 2>&1; then
    echo "secret/$name exists (unchanged)"
    continue
  fi
  # 32 URL-safe characters: no quoting problems in JDBC URLs or shell.
  password="$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 32)"
  kubectl -n "$NAMESPACE" create secret generic "$name" --from-literal=password="$password" >/dev/null
  kubectl -n "$NAMESPACE" label secret "$name" app.kubernetes.io/part-of=globalcorp >/dev/null
  echo "secret/$name created"
done
