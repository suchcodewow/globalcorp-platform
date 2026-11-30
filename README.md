# globalcorp-platform

The shared pieces of the Globalcorp demo estate: the Kubernetes namespace, the databases, the
schema jobs, a one-command deploy, and a Docker Compose file that runs the whole estate on one
machine.

| Path | What it is |
|---|---|
| `namespace/` | Namespace (Pod Security "restricted"), ResourceQuota, LimitRange, NetworkPolicies |
| `charts/globalcorp-postgres` | PostgreSQL 17: one database and login each for insurance and retail |
| `charts/globalcorp-mysql` | MySQL 8.4 LTS for finance |
| `charts/globalcorp-schemas` | Liquibase jobs that apply each service's changelog from its repo (the no-Harness path) |
| `scripts/` | `create-secrets.sh`, `deploy.sh`, `teardown.sh`, `validate.sh` |
| `docker-compose.yml` | The whole estate locally, built from the sibling repos |
| `.harness/` | CI pipeline for this repo; see [docs/harness.md](docs/harness.md) for CD and DB DevOps |

## Run everything locally (Docker only)

Two ways, same result: the UI on http://localhost:8080 (log in with any username), the services on
8081 (finance), 8082 (insurance) and 8083 (retail), PostgreSQL and MySQL with every schema applied by
Liquibase. About 1 GiB of RAM once running.

**From source** (clone the other repos next to this one: `../globalcorp-heritage`,
`../globalcorp-finance`, `../globalcorp-insurance`, `../globalcorp-retail`):

```bash
docker compose up --build -d
```

**From the CI images in Harness Artifact Registry** (needs only this repo):

```bash
docker login pkg.harness.io -u <your Harness email>     # password: a Harness PAT
docker compose -f docker-compose.yml -f docker-compose.registry.yml up -d
GLOBALCORP_TAG=<commit-sha> docker compose -f docker-compose.yml -f docker-compose.registry.yml up -d   # a specific build
```

The CI images are `linux/amd64`; on Apple silicon Docker runs them under emulation, so they start
more slowly. Building from source gives native images.

Either way, `docker compose down -v` (with the same `-f` files) removes everything, including data.

## Deploy to Kubernetes (without Harness)

Needs `kubectl`, `helm` and `git`. Images come from the project's private Harness Artifact Registry, so
export `HAR_USERNAME` (your Harness email) and `HAR_TOKEN` (a Harness PAT) to have `deploy.sh` create the
`globalcorp-har` pull secret.

```bash
scripts/deploy.sh                 # db mode: namespace, secrets, databases, schemas, services, UI
MODE=memory scripts/deploy.sh     # services and UI only, in-memory data
kubectl -n globalcorp port-forward svc/globalcorp-heritage 8080:8080
scripts/teardown.sh               # KEEP_DATA=1 keeps database volumes and passwords
```

`create-secrets.sh` generates a random password per database login and stores it in a Secret.
It never prints passwords and never replaces an existing Secret. The database charts and the
service charts read the same Secrets, so they always agree.

## Namespace budget

| Component | Mem request | Mem limit | Measured |
|---|---|---|---|
| heritage (UI) | 256Mi | 512Mi | ~170–250Mi |
| finance (.NET) | 128Mi | 256Mi | ~56–106Mi |
| insurance (Python) | 96Mi | 192Mi | ~42–74Mi |
| retail (Kotlin) | 192Mi | 320Mi | ~115Mi |
| postgres | 256Mi | 512Mi | ~25–64Mi |
| mysql | 384Mi | 768Mi | ~190–250Mi |
| schema job (one at a time) | 256Mi | 384Mi | short-lived |
| **Total (db mode)** | **~1.3Gi** | **~2.5Gi** | |

The ResourceQuota allows 2.5Gi of requests and 4Gi of limits, which leaves room for a rolling
update's extra pod and a schema job.

## Security posture

Every pod, databases included, runs as a numeric non-root user with all capabilities dropped,
no privilege escalation and the RuntimeDefault seccomp profile. The namespace enforces the
**restricted** Pod Security Standard, so anything that doesn't is rejected. Root filesystems are
read-only except in the Liquibase container, which installs the MySQL driver at start-up.

NetworkPolicies allow traffic only from inside the namespace, except to the UI.

## Validate

```bash
scripts/validate.sh    # helm lint + template for every chart, then kubeconform (Docker only)
```

## Notes

- PostgreSQL creates the per-service databases only when its volume is empty. To add a database
  later, create it by hand or recreate the volume.
- Schemas belong to each service's Liquibase changelog, never to these charts.
