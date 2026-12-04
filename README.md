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
| `scripts/` | `create-secrets.sh`, `deploy.sh`, `teardown.sh`, `validate.sh`, `harness-bootstrap.sh`, `build-labs.py` |
| `docker-compose.yml` | The whole estate locally, built from the sibling repos |
| `labs/` | Workshop lab guides, "Securely build and deploy with Harness"; see [labs/README.md](labs/README.md) |
| `.harness/` | This repo's Build pipeline; see [docs/harness.md](docs/harness.md) for every pipeline, deploys and Database DevOps |

## Run everything locally (Docker only)

Two ways, same result: the UI on http://localhost:8080 (log in with any username), the services on
8081 (finance), 8082 (insurance) and 8083 (retail), PostgreSQL and MySQL with every schema applied by
Liquibase. About 1 GiB of RAM once running.

**From source** (clone the other repos next to this one: `../globalcorp-heritage`,
`../globalcorp-finance`, `../globalcorp-insurance`, `../globalcorp-retail`):

```bash
docker compose up --build -d
```

**From the images in Harness Artifact Registry** (needs only this repo; the registry is public):

```bash
docker compose -f docker-compose.yml -f docker-compose.registry.yml up -d
GLOBALCORP_TAG=<run number> docker compose -f docker-compose.yml -f docker-compose.registry.yml up -d   # a specific build
```

The images are `linux/amd64`; on Apple silicon Docker runs them under emulation, so they start
more slowly. Building from source gives native images.

Either way, `docker compose down -v` (with the same `-f` files) removes everything, including data.

## Day-to-day development scripts

Wrappers around Docker Compose for the common scenarios (all in `scripts/`, run from anywhere):

| Script | Scenario |
|---|---|
| `up.sh` | Everything in Docker. Builds only images that don't exist yet; `--build` rebuilds them all. |
| `up-backends.sh` | Only the services and databases in Docker (finance :8081, insurance :8082, retail :8083). Stops the containerized UI to free port 8080. `--build` rebuilds the images. |
| `ui-local.sh` | Runs the UI from `../globalcorp-heritage` with Maven against the Docker services and databases. `--skip-backends` if they're already up; `--stub` for no Docker at all. |
| `rebuild.sh [service...]` | Applies new database changesets, then rebuilds and restarts the named services (`finance`, `insurance`, `retail`, `heritage`, or `all`). Data is kept. |
| `down.sh` | Stops the containers and keeps the data. `--wipe` also deletes the database volumes. |

The usual fast loop is `up-backends.sh` once, then `ui-local.sh`; edit templates and CSS, run
`./mvnw -q process-resources` in the heritage repo, and refresh. After changing a backend, run
`rebuild.sh retail` (or whichever service). Rebuilding needs to pull base images; if a build fails with
`x509: certificate signed by unknown authority` (a corporate TLS proxy such as Zscaler), add that proxy's root
CA to Docker Desktop's trusted certificates, or skip the rebuild for services you haven't changed. Don't `rebuild.sh heritage` while the local UI is running,
because the container takes port 8080 back.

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
restricted Pod Security Standard, so anything that doesn't comply is rejected. Root filesystems are
read-only except in the Liquibase container, which installs the MySQL driver at start-up.

NetworkPolicies allow traffic only from inside the namespace, except to the UI.

## Validate

```bash
scripts/validate.sh    # helm lint + template for every chart, then kubeconform (Docker only)
```

## Notes

- PostgreSQL creates the per-service databases only when its volume is empty. To add a database
  later, create it by hand or recreate the volume.
- Each service's Liquibase changelog owns its schema. These charts don't define any.
