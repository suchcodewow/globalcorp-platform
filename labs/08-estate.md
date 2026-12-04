Retail is done. The other three services already carry finished pipelines in their repositories,
built the same way as yours: scan, test, build, sign, verify, approve, deploy. In this lab you run
them and sign in to the whole application.

## Create the three pipelines

For each of **finance**, **insurance** and **heritage**:

1. In **Code Repository**, open `globalcorp-<service>` and open `.harness/pipelines/<service>.yaml`.
   Copy its whole content.
2. In **Pipelines**, create a new pipeline named `globalcorp-<service>`, stored **inline**, switch to
   **YAML**, replace everything with what you copied, and save.

:::tip Read one before you run it
Open `finance.yaml` and compare it with your retail pipeline. Only the tests differ: .NET's `dotnet
test` against MySQL instead of Gradle against PostgreSQL. Everything from the image onward is the
same, because every team in the organization builds on the same shared pieces.
:::

## Deploy the back ends first

Heritage is the front end and calls the other three, so deploy them first:

1. Run **globalcorp-finance** and **globalcorp-insurance**. They can run at the same time.
2. Approve each one when it asks.
3. When both are deployed, run **globalcorp-heritage** and approve it.

:::success It worked if
All four pipelines are green, and each one's **Smoke Test** shows the service as healthy in
`{{projectSlug}}-<service>`.
:::

## Sign in

Heritage's smoke test calls its sign-in page inside the cluster. If your organizer has published the
heritage service outside the cluster, they'll give you its address. Sign in with any username: the
dashboard greets you by name, and the finance, insurance and retail pages show data from the
services you just deployed.

:::details What heritage was told about the others
When heritage's chart is packaged, the pipeline writes the addresses of the other three services
into it: `http://globalcorp-<service>.{{projectSlug}}-<service>.svc.cluster.local:8080`. That's why
the order matters: heritage expects those services to be there when it starts.
:::

## What you built

Every service in your project now goes through the same path to the cluster:

1. Secrets and code are scanned before anything is built.
2. Tests run, and Test Intelligence picks only the ones a change can affect.
3. The image is scanned, signed, and shipped with its provenance and SBOM.
4. The deploy runs only an image the pipeline signed, and only after a person approves it.
5. A failed rollout or smoke test rolls itself back.

Nothing in it is specific to you. Your project's name fills in every registry and namespace, so the
same pipelines run unchanged for everyone in the room.
