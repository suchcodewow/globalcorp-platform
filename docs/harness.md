# Harness setup

Everything Globalcorp needs in Harness: the v1 (Harness 3.0) pipelines, the org-level pieces they
share, the per-project registries, and what the cluster must provide. It is written for workshops,
where one org holds many attendee projects that all deploy into one shared cluster.

## Pipelines

Each repo carries its own v1 pipeline in `.harness/pipelines/`:

| Pipeline | Repo file | Stages |
|---|---|---|
| `globalcorp-heritage` | `globalcorp-heritage/.harness/pipelines/heritage.yaml` | Build, Deploy |
| `globalcorp-finance` | `globalcorp-finance/.harness/pipelines/finance.yaml` | Build, Deploy |
| `globalcorp-insurance` | `globalcorp-insurance/.harness/pipelines/insurance.yaml` | Build, Deploy |
| `globalcorp-retail` | `globalcorp-retail/.harness/pipelines/retail.yaml` | Build, Deploy |
| `globalcorp-platform` | `.harness/pipelines/platform.yaml` | Build (lint, render and schema-check every chart) |

**Build** runs on Harness Cloud: tests (Test Intelligence plus integration tests), then
`buildAndPushToHAR` pushes the image to `<project>-globalcorp`, then the chart is packaged with that
image written into `values.yaml` (`image.ref`) and pushed to `<project>-globalcorp-charts` as
version `1.0.<run number>`.

**Deploy** is a Kubernetes rolling deploy (`k8sRollingDeployStep`, with `k8sRollingRollbackStep` on
failure). It installs the chart version this run built. The stage runs as a pod in the delegate's
namespace (`deploy_runner_namespace`), so no step needs the delegate host's tools.

`<project>` is always the project identifier in lower case with `_` turned into `-`
(`<+project.identifier.toLowerCase().replace("_", "-")>`). Attendee `jauntybadger` gets registries
`jauntybadger-globalcorp` and `jauntybadger-globalcorp-charts` and namespaces `jauntybadger-heritage`,
`jauntybadger-finance`, `jauntybadger-insurance` and `jauntybadger-retail`. No pipeline names an org or
project, so the same files work in every project.

Deploy the three backends before heritage: the UI's chart points at
`http://globalcorp-<service>.<project>-<service>.svc.cluster.local:8080`.

## Org-level pieces

These live in the org (`globalcorp` here), so the workshop orchestrator's org-content copy carries
them into every workshop org and every attendee project can use them.

| Kind | Identifier | Notes |
|---|---|---|
| Connector (Kubernetes) | `globalcorp_cluster` | Inherit from delegate, selector `harness-delegate` |
| Connector (OCI Helm) | `globalcorp_charts` | `pkg.harness.io/<account>`, anonymous. Charts come from the public `<project>-globalcorp-charts` registries |
| Connector (Docker) | `dockerhub` | Anonymous; pulls build images |
| Environment | `dev` | Pre-production |
| Infrastructure | `globalcorp_cluster` (in `dev`) | Kubernetes direct, namespace `<+project.identifier>-<+service.identifier>`, release name `<+service.identifier>`. The pipelines pass the slugged namespace to the deploy and rollback steps |
| Services | `heritage`, `finance`, `insurance`, `retail` | Helm chart `globalcorp-<service>` from `org.globalcorp_charts`, base path `/<project>-globalcorp-charts`, version `<+inputs.chart_version>` |
| Variable | `deploy_runner_namespace` | Namespace the Deploy stage pod starts in: the Delegate 3.x namespace (`harness` here) |

## Per-project pieces

Each attendee project needs the four service repos (Harness Code, imported with their `.harness`
folder), the pipelines imported from those repos, and two registries:

```bash
HARNESS_API_KEY=<PAT> scripts/harness-bootstrap.sh <org> <project> [<project> ...]
```

The script creates `<project>-globalcorp` (Docker) and `<project>-globalcorp-charts` (Helm), both
public, and leaves existing ones alone. A pipeline can't create them itself: the HAR token a run gets
can push packages but can't manage registries.

The registries are public because the cluster pulls images and the Deploy stage fetches charts
without credentials. Everything in them is built from public source.

## Cluster requirements

- A **Delegate 3.x** (runner-enabled), tagged `harness-delegate`. v1 Deploy stages fail on the older
  delegate ("Failed to connect to 127.0.0.1:3000").
- The delegate namespace's `default` service account must be able to manage the cluster. The Deploy
  stage pod runs as it, and the rolling deploy uses its credentials (inherit from delegate). The
  delegate's Helm install grants this.
- Namespaces are created on first deploy. They don't get the `namespace/` bootstrap (quota, limit
  range, network policies, restricted Pod Security). Every pod already sets its own requests, limits
  and restricted security context.

Each Deploy run starts a step pod of about 600Mi / 0.5 CPU in the delegate namespace for a few
minutes. Size the cluster for the number of attendees deploying at once, not only for the apps.

## Why it's built this way

These are the limits of v1 deploys in this account (December 2026) that shaped the design:

- A service with a Harness Artifact Registry artifact source fails ("Template not found at path:
  templates/artifacts/no-op-template.yaml"). So the Build stage bakes the image into the chart instead.
- Separate Values manifests (inline or file) aren't applied. Values paths resolve against
  `/harness/<manifest id>/`, not the downloaded chart, so values inside the chart can't be layered
  either.
- The Harness Artifact Registry Helm manifest store is behind a feature flag that's off. So charts come
  through the generic OCI Helm connector.
- An infrastructure namespace that calls a method (`.toLowerCase()`, `.replace()`) resolves to empty and the
  deploy falls back to `default`. Step inputs accept the same expression, so the pipelines set the namespace there.
- The Delegate 3.x image has no `git` and no Docker socket. That rules out charts from Harness Code and
  the delegate runtime, so the Deploy stage uses the Kubernetes runtime.

If these change, the natural next step is an artifact source on each service and a chart read
straight from the repo.

## Database DevOps

Not wired into the pipelines yet; they deploy in-memory storage. With Harness Database DevOps, don't
install `charts/globalcorp-schemas`. Create one database schema per service, each pointing at its repo
and `db/changelog/changelog.yaml`, and one database instance per schema. The database for each service
belongs in that service's namespace:

| Schema | JDBC URL (in cluster) | User | Password Secret |
|---|---|---|---|
| finance | `jdbc:mysql://globalcorp-mysql.<project>-finance:3306/finance` | `finance` | `globalcorp-finance-db` |
| insurance | `jdbc:postgresql://globalcorp-postgres.<project>-insurance:5432/insurance` | `insurance` | `globalcorp-insurance-db` |
| retail | `jdbc:postgresql://globalcorp-postgres.<project>-retail:5432/retail` | `retail` | `globalcorp-retail-db` |

Apply each schema in the pipeline before rolling out its service. Each service's readiness probe
returns 503 until its schema is applied, so a rollout started early just waits.

Changeset file names: Liquibase identifies a changeset by id, author and file path. The schemas chart
and this repo's docker-compose run Liquibase from the repo root, so paths are recorded as
`db/changelog/changes/...`. If Harness records a different path, don't mix the two on one database:
pick one tool per database, or start from an empty database.

## Without Harness

`scripts/deploy.sh` installs the whole estate into one `globalcorp` namespace with plain kubectl and
helm, pulling `pkg.harness.io/8mh-fiihquaplub6k0cd-w/default-globalcorp/globalcorp-<service>:${IMAGE_TAG:-latest}`
(public, so no pull secret is needed).
