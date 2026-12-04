Now add a **Deploy** stage that rolls retail out to the shared Kubernetes cluster, into your own
namespace, and checks that the service answers.

## Add the Deploy stage

Open the `globalcorp-retail` pipeline, switch to **YAML**, replace everything with this, and save:

@@pipeline lab04@@

The Build stage is unchanged. The new `deploy` stage names three things:

- **What** to deploy: the organization's `retail` **service**. It points at the `globalcorp-retail`
  chart in your `{{projectSlug}}-globalcorp-charts` registry, at the version this run built.
- **Where** to deploy: the `dev` **environment** and its `globalcorp_cluster` **infrastructure**.
- **How** to deploy: a **rolling deploy** into `{{projectSlug}}-retail`, and a **rolling rollback**
  if anything in the stage fails.

The **Smoke Test** runs inside the cluster after the rollout. It calls the service's readiness check
and its home page at `globalcorp-retail.{{projectSlug}}-retail.svc.cluster.local`.

:::details Why the namespace is set on the step
Every attendee deploys the same service to the same infrastructure, so the namespace has to come
from your project: `<+project.identifier.toLowerCase().replace("_", "-")>-retail` gives
`{{projectSlug}}-retail`. The deploy and rollback steps take the namespace as an input, so it's
worked out there.
:::

## Run it

Run the pipeline with the defaults. When the Build stage finishes, the Deploy stage starts.

:::success It worked if
- the **Rolling Deploy** step reports the `globalcorp-retail` deployment as ready in `{{projectSlug}}-retail`;
- the **Smoke Test** log shows `{"status":"Healthy"}` followed by the service's own reply, which names `globalcorp-retail`.
:::

## Try it: what rollback protects

The stage's `on-failure` rule rolls the release back if any step fails, including the smoke test.
A deploy that can't pass its own check leaves the last good version running instead of a broken
one. You'll see a failure stop the line in the next lab.

:::details Where is the deploy running?
The Deploy stage starts a short-lived pod in the namespace named by the organization variable
`deploy_runner_namespace`, next to the delegate. It uses the delegate's access to the cluster, so
the pipeline itself never holds a cluster credential.
:::
