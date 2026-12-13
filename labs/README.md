# Workshop: Securely build and deploy with Harness

Lab guides for the Workshop Orchestrator's `/labs`. Attendees take Globalcorp Retail from source to
a scanned, signed, approved deployment, then deploy the rest of the estate. Each guide is one lab
guide in the orchestrator; the workshop lists them in this order.

| # | Guide title | File | Summary |
| --- | --- | --- | --- |
| 0 | Welcome to Globalcorp | `00-welcome.md` | Your project, the application, and what you'll build |
| 1 | Find your way around | `01-explore.md` | Your repositories, and what the organization shares with you |
| 2 | Create your registries | `02-registries.md` | A Docker and a Helm registry in Harness Artifact Registry |
| 3 | Build and test | `03-build.md` | A Build stage: Test Intelligence, then the image and chart |
| 4 | Deploy to Kubernetes | `04-deploy.md` | A rolling deploy into your namespace, with a smoke test and rollback |
| 5 | Shift security left | `05-shift-left.md` | Secret, code and image scans, and a leaked secret stopping the build |
| 6 | Secure the supply chain | `06-supply-chain.md` | Sign, attest and SBOM the image; deploy only what's signed |
| 7 | Approve before you ship | `07-approval.md` | A manual approval between the signature check and the rollout |
| 8 | Deploy the whole estate | `08-estate.md` | Finance, insurance and heritage, back ends first |

Guides use the orchestrator's placeholders: `{{project}}`, `{{projectSlug}}`, `{{org}}`,
`{{projectUrl}}` and `{{orgUrl}}`. `{{projectSlug}}` needs the orchestrator change that adds it.

## Editing

Edit `labs/src/`, never `labs/*.md`, then render:

```bash
python3 scripts/build-labs.py
```

Then upload to the orchestrator, where the workshop is **Globalcorp Full Build out**
(`/labs/globalcorp-full-build-out`). A later run updates the same guides in place:

```bash
WO_TOKEN=<orchestrator API token> python3 scripts/publish-labs.py
```

Labs 3 to 7 embed a full pipeline each. They are cut from the finished pipeline,
`globalcorp-retail/.harness/pipelines/retail.yaml` (lab 7 is that file, unchanged), so change the
pipeline there and re-render. The other three services' pipelines are generated the same way, from
retail's.

## Setting up a workshop

What has to be true before attendees start, in the order it's needed:

1. **Orchestrator.** It must copy services with the org content, and offer `{{projectSlug}}`
   (wsorchestrator PR #231). Workshop clusters need a Delegate 3.x next to the legacy delegate
   (PR #232): v1 Deploy stages don't run on the legacy one.
2. **Template source.** Settings → Templates names the `globalcorp` org, so each workshop org gets
   the connectors `globalcorp_cluster`, `globalcorp_charts` and `dockerhub`, the `dev` environment
   and its `globalcorp_cluster` infrastructure, the four services, and the variable
   `deploy_runner_namespace` (`harness`).
3. **Repositories.** The four service repos, imported at **project** scope (attendees edit retail in
   lab 5): `suchcodewow/globalcorp-heritage`, `-finance`, `-insurance` and `-retail`.
4. **Attendees** are project admins, so they can create registries and pipelines and approve deploys.

Attendees create their own registries in lab 2. To create them ahead of time instead, run
`scripts/harness-bootstrap.sh <org> <project>...` with a PAT, and skip lab 2.

## Timings

Measured on a retail run with a warm cache: the full lab-7 Build stage (scans, tests, image, image
scan, provenance, signing, SBOM, chart) took 5 minutes, and the Deploy stage about 2.5 minutes
plus the time to approve. A project's first run has no cache and takes longer.

## Known gaps

- **No browser access to the app.** The services aren't exposed outside the cluster, so attendees
  see them working through each pipeline's smoke test. Lab 8 says the organizer may publish
  heritage. To give attendees a URL, expose `globalcorp-heritage` per namespace (an Ingress or a
  LoadBalancer service).
- **UI paths aren't verified.** The guides name Harness 3.0 screens ("Artifact Registry", "Security
  Tests", the YAML editor) without screenshots. Do a dry run in a workshop org first.
- **Lab 8's pipelines come from git, pasted in.** Importing a v1 pipeline from git failed through
  the API (HTTP 500). Try the UI's import in the dry run; if it works, lab 8 could import instead.
