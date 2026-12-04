Scans tell you what's *in* an image. Supply chain security answers two more questions before it's
deployed: **did this pipeline build it**, and **has it been changed since**? In this lab the Build
stage signs the image and records how it was made, and the Deploy stage refuses an image that isn't
signed.

## Add signing, provenance and an SBOM

Replace the pipeline YAML with this, and save:

@@pipeline lab06@@

In the Build stage, after the image is pushed:

| Step | What it adds |
| --- | --- |
| **Record Image Reference** | Works out `{{projectSlug}}-globalcorp/globalcorp-retail:<run number>` once, for the steps after it |
| **SLSA Provenance** | A signed record of how the image was built: which pipeline, which commit, which run |
| **Sign Image** | A Cosign signature on the image's digest, made with Harness keyless signing. No signing key to manage or leak |
| **Generate SBOM** | A Software Bill of Materials: every package inside the image, with versions and licenses, also signed |

In the Deploy stage, **Verify Image Signature** runs before anything is rolled out. It checks the
image against the signature the Build stage made, and the deploy stops there if it doesn't match.

:::details Why the SBOM step runs last
The SBOM step publishes an output named `type`, and later steps in the same stage inherit it as an
environment variable. The provenance and signing tools read `type` too, so they run first.
:::

## Run it

Run the pipeline with the defaults.

:::success It worked if
- in the Build stage, **SLSA Provenance**, **Sign Image** and **Generate SBOM** are green;
- in the Deploy stage, **Verify Image Signature** is green before the **Rolling Deploy**;
- the run's supply chain details list the SBOM, the provenance and the signature for your image.
  You'll also find them on the image's page in Artifact Registry.
:::

## Look at what you shipped

Open the SBOM from the run. It answers a question every security team gets the day a new
vulnerability is announced: "do we run that library anywhere?" It also flags components that are
outdated or close to end of life, so you can see your exposure before someone asks.

:::tip What verification protects
Signing happens in the pipeline, with an identity only that pipeline has. An image pushed to the
registry any other way, rebuilt on a laptop or swapped after the build, has no matching signature,
and the Deploy stage won't roll it out.
:::
