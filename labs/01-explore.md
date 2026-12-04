Before building anything, find what you have to work with: your code, and the pieces your
organization shares with every project in it.

## Your code

1. [Open your project]({{projectUrl}}) and go to **Code Repository**.
2. You'll find the four Globalcorp repositories. Open **globalcorp-retail**.
3. Look at three folders:
   - `src/`: the Kotlin service, with its unit tests in `src/test` and database tests in `src/integrationTest`.
   - `chart/retail/`: the Helm chart that runs the service in Kubernetes.
   - `.harness/pipelines/retail.yaml`: the finished pipeline. You'll build up to it over the next labs.

:::note These are your copies
The repositories were copied into your project when the workshop was set up. Change anything you
like: nobody else sees it.
:::

## What your organization shares

Platform teams usually set up the shared parts of delivery once, and let every team use them. In
Harness that means putting them in the **organization** instead of each project. Open the
[{{org}} organization]({{orgUrl}}) and find these:

| Kind | Name | What it's for |
| --- | --- | --- |
| Connector | `globalcorp_cluster` | Reaches the shared Kubernetes cluster through the delegate running in it |
| Connector | `globalcorp_charts` | Reads Helm charts from the Harness Artifact Registry |
| Connector | `dockerhub` | Pulls the tool images that build steps run in |
| Environment | `dev` | Where you deploy to. Its infrastructure, `globalcorp_cluster`, points at the cluster |
| Service | `retail` (and three more) | Describes what a deploy installs: the `globalcorp-retail` Helm chart |
| Variable | `deploy_runner_namespace` | The namespace where Deploy stages run their work |

Your pipeline refers to these with an `org.` prefix, for example `org.globalcorp_cluster`. You
don't own them and can't change them. A platform team changes them once, for everyone.

:::tip Why this matters for security
Nobody in the room holds a cluster credential. The connector reaches the cluster through a delegate
the platform team installed, so access lives in one place and can be revoked in one place.
:::

## Check

You're ready for the next lab when you've seen:

- [ ] the four repositories in your project
- [ ] the `dev` environment and the `retail` service in the organization
