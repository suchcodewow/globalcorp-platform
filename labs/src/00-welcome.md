Over the next few labs you take one service from source code to a signed, scanned, approved
deployment running in Kubernetes. Every step runs in Harness, in your own project.

## Your workspace

You have a Harness project of your own: **{{project}}** in the **{{org}}** organization.
[Open your project]({{projectUrl}}) in a new tab and keep it open beside this guide.

Everything you build is named after your project, so nothing you do collides with anyone else in the
room. Kubernetes and the artifact registry can't use capital letters or underscores, so they spell
your project **{{projectSlug}}**. You'll see that name a lot.

:::tip Copy, don't type
Every command and every block of YAML in these guides has a copy button, and your own names are
already filled in. If a value still shows in double braces instead of your own name, open the
details link at the top of the page and enter your project there.
:::

## The application

Globalcorp is a small company with four services, each in its own repository:

| Service | What it does | Built with |
| --- | --- | --- |
| `globalcorp-heritage` | The web front end customers sign in to | Java, Spring Boot |
| `globalcorp-finance` | Accounts and payments | .NET |
| `globalcorp-insurance` | Policies and claims | Python, FastAPI |
| `globalcorp-retail` | The product catalog and orders | Kotlin, Ktor |

The front end calls the other three over HTTP. In these labs each service runs in its own Kubernetes
namespace in a cluster the whole room shares: yours are `{{projectSlug}}-heritage`,
`{{projectSlug}}-finance`, `{{projectSlug}}-insurance` and `{{projectSlug}}-retail`.

## What you'll build

You start with **retail** and grow one pipeline a lab at a time:

1. **Look around.** Find the code, and the pieces your organization already shares with you.
2. **Registries.** Create the places your images and charts are stored.
3. **Build.** Run the tests with Test Intelligence, then build and publish the image and Helm chart.
4. **Deploy.** Roll the service out to Kubernetes, and check that it answers.
5. **Shift left.** Scan for secrets, risky code and vulnerable packages, and see a leaked secret stop the build.
6. **Supply chain.** Sign the image, record where it came from, and refuse to deploy anything unsigned.
7. **Approval.** Put a person between a finished build and production.
8. **The whole estate.** Deploy the other three services and sign in to the running application.

Each lab replaces the whole pipeline with the next version, so if a lab goes wrong you can paste
that lab's pipeline and carry on.
