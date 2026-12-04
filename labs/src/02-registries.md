A build has to put what it makes somewhere. You'll use the **Harness Artifact Registry** for both
things your pipeline produces: the container image and the Helm chart.

## Create two registries

Create both in your project. The pipeline expects these exact names:

| Registry name | Type | Holds |
| --- | --- | --- |
| `{{projectSlug}}-globalcorp` | Docker | Container images |
| `{{projectSlug}}-globalcorp-charts` | Helm | Helm charts |

For each one:

1. [Open your project]({{projectUrl}}) and go to **Artifact Registry**.
2. Create a new registry and choose its type: **Docker** for the first, **Helm** for the second.
3. Enter the registry name from the table:

   ```text
   {{projectSlug}}-globalcorp
   ```

   ```text
   {{projectSlug}}-globalcorp-charts
   ```

4. Set its visibility to **Public**, then create it.

:::warning Make both registries public
The cluster pulls your image and chart without a password, so a private registry makes the deploy
fail with an authorization error. That's fine for this workshop, because everything in them is built
from public source. In your own organization, you would keep registries private and give the
cluster a pull credential.
:::

:::details Why the names use {{projectSlug}}
Registry names are unique across the whole Harness account, and everyone in the room is building
the same application. Starting each name with your project keeps yours apart from everyone else's.
:::

## Check

- [ ] `{{projectSlug}}-globalcorp` (Docker) and `{{projectSlug}}-globalcorp-charts` (Helm) both
      appear in your Artifact Registry, both public.
