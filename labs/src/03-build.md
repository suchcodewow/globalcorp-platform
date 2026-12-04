Your first pipeline has a single **Build** stage. It runs on Harness Cloud, so there's no build
machine to set up. It runs retail's tests, builds the container image, and publishes the image and
the Helm chart to your registries.

## Create the pipeline

1. [Open your project]({{projectUrl}}) and go to **Pipelines**.
2. Create a new pipeline named `globalcorp-retail`, stored **inline** in Harness.
3. Switch the editor to **YAML**, select everything in it, and replace it with this:

@@pipeline lab03@@

4. Save the pipeline.

:::details What's in this YAML
- **`clone`**: checks out `globalcorp-retail` from your project's repository, on the branch you run it with.
- **`runtime: cloud`**: a fresh Linux machine on Harness Cloud for every run.
- **`cache`**: keeps Gradle's downloads between runs, so the second build is faster than the first.
- **Intelligent Tests**: runs the unit tests with **Test Intelligence**, which works out which tests a change can affect and runs only those.
- **PostgreSQL Integration Tests**: starts a real PostgreSQL database in Docker and tests against it.
- **Build and Push Image**: builds the `Dockerfile` and pushes `globalcorp-retail` to `{{projectSlug}}-globalcorp`, tagged with the run number and `latest`.
- **Package and Push Chart**: writes the exact image this run built into the chart, then pushes the chart to `{{projectSlug}}-globalcorp-charts` as version `1.0.<run number>`.
:::

## Run it

1. Select **Run**. Leave `branch` as `main` and `chart_version` as it is.
2. Watch the steps go by. A first run takes a few minutes, mostly downloading dependencies.

:::success It worked if
- every step is green;
- the run's **Tests** tab lists the unit and integration tests, all passing;
- in Artifact Registry, `{{projectSlug}}-globalcorp` has a `globalcorp-retail` image and
  `{{projectSlug}}-globalcorp-charts` has a `globalcorp-retail` chart.
:::

## Try it: run it again

Run the pipeline a second time without changing anything. It's faster, because the cache already
has Gradle's downloads. Test Intelligence also needs its first run to learn which tests cover which
code. From now on, a change that touches only one class runs only that class's tests.

:::warning If the image push fails
"Not found" or "unauthorized" when pushing almost always means a registry is missing or named
differently. Check that both names from the registries lab match exactly.
:::
