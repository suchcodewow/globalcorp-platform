# Harness setup

This repo holds what every Globalcorp service shares: the namespace, the databases and the
schema jobs. It's host-neutral (no GitHub Actions), so Harness can read it through a GitHub
connector or from Harness Code.

## CI

`.harness/pipelines/platform-ci.yaml` runs `scripts/validate.sh`, which lints and renders every
chart and checks the output against the Kubernetes schemas. There are no unit tests, so Test
Intelligence doesn't apply here.

## CD: suggested shape

One **environment** (for example `globalcorp-demo`) with one **infrastructure definition** that
points at the `globalcorp` namespace. Then:

| Harness service | Chart | Notes |
|---|---|---|
| `globalcorp-postgres` | `charts/globalcorp-postgres` (this repo) | Deploy once; rarely changes |
| `globalcorp-mysql` | `charts/globalcorp-mysql` (this repo) | Deploy once; rarely changes |
| `globalcorp-finance` | `chart/finance` (finance repo) | `storage.mode=db` |
| `globalcorp-insurance` | `chart/insurance` (insurance repo) | `storage.mode=db` |
| `globalcorp-retail` | `chart/retail` (retail repo) | `storage.mode=db` |
| `globalcorp-heritage` | `chart/heritage` (heritage repo) | `services.*.mode=http` |

Bootstrap the namespace once (`kubectl apply -k namespace/` and `scripts/create-secrets.sh`), or
put those in a pipeline step that runs on the delegate.

## Database DevOps

With Harness Database DevOps, **don't install `charts/globalcorp-schemas`**. Instead create one
database schema per service, each pointing at its repo and `db/changelog/changelog.yaml`, and
one database instance per schema:

| Schema | JDBC URL (in cluster) | User | Password Secret |
|---|---|---|---|
| finance | `jdbc:mysql://globalcorp-mysql:3306/finance` | `finance` | `globalcorp-finance-db` |
| insurance | `jdbc:postgresql://globalcorp-postgres:5432/insurance` | `insurance` | `globalcorp-insurance-db` |
| retail | `jdbc:postgresql://globalcorp-postgres:5432/retail` | `retail` | `globalcorp-retail-db` |

Apply each schema in the deploy pipeline before rolling out its service. Each service's readiness
probe returns 503 until its schema is applied, so a rollout started early just waits.

**Changeset file names.** Liquibase identifies a changeset by id, author and file path. The
schemas chart and this repo's docker-compose run Liquibase from the repo root, so paths are
recorded as `db/changelog/changes/...`. If Harness records a different path, don't mix the two
on one database: pick one tool per database, or start from an empty database.

## Images

Deployments pull `pkg.harness.io/8mh-fiihquaplub6k0cd-w/globalcorp-images/globalcorp-<service>` from the
project's Harness Artifact Registry, which the service CI pipelines push to. The registry is private,
so clusters need a `docker-registry` pull secret (`scripts/deploy.sh` creates `globalcorp-har` from
`HAR_USERNAME` / `HAR_TOKEN`). In Harness CD, use a Harness Artifact Registry artifact source instead.
`scripts/deploy.sh` takes `IMAGE_TAG` (default `latest`).
