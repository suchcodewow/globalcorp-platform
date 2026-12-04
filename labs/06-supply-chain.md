Scans tell you what's *in* an image. Supply chain security answers two more questions before it's
deployed: **did this pipeline build it**, and **has it been changed since**? In this lab the Build
stage signs the image and records how it was made, and the Deploy stage refuses an image that isn't
signed.

## Add signing, provenance and an SBOM

Replace the pipeline YAML with this, and save:

```yaml title="globalcorp-retail pipeline"
pipeline:
  id: globalcorp_retail
  name: globalcorp-retail
  description: Scan, test, build, sign and deploy Globalcorp Retail into <project>-retail on the shared cluster.
  tags:
    app: globalcorp
    component: retail
  inputs:
    branch:
      type: string
      default: main
      description: Branch to build and deploy.
    chart_version:
      type: string
      default: 1.0.<+pipeline.sequenceId>
      description: Chart version to deploy. The default is the chart this run builds.
  clone:
    repo: globalcorp-retail
    ref:
      type: branch
      name: ${{inputs.branch}}
  stages:
    # Test Intelligence runs `./gradlew test` (src/test, no database). The Gradle wrapper is pinned to
    # 9.0.0, inside TI's supported 7.x-9.0.x range. PostgreSQL tests (src/integrationTest) use
    # Testcontainers on the build VM's Docker daemon.
    - id: build
      name: Build
      runtime: cloud
      platform:
        os: linux
        arch: amd64
      env:
        GRADLE_USER_HOME: /harness/.cache/gradle
      cache:
        enabled: true
        key: gradle-{{ checksum "gradle/libs.versions.toml" }}
        paths:
          - /harness/.cache/gradle/caches
          - /harness/.cache/gradle/wrapper
      steps:
        # Security scans fail the build at the severity set here. Gitleaks rates a hardcoded secret
        # medium, so the secret scan fails on medium; the code and image scans fail on critical.
        - id: secrets
          name: Secret Scan
          template:
            uses: gitleaksStep
            with:
              severity: medium
        - id: code_scan
          name: Code Scan
          template:
            uses: semgrepStep
            with:
              severity: critical
        - id: test
          name: Intelligent Tests
          run-test:
            container:
              connector: org.dockerhub
              image: eclipse-temurin:21-jdk
            shell: sh
            script: ./gradlew --no-daemon test
            match:
              - "src/test/kotlin/**/*Test.kt"
            report:
              type: junit
              paths:
                - "build/test-results/test/*.xml"
        - id: integration_tests
          name: PostgreSQL Integration Tests
          run:
            shell: bash
            # The VM's default Java is 11; Gradle 9 needs 17+, so pick the preinstalled JDK 21.
            script: |
              for d in "${JAVA_HOME_21_X64:-}" "${JAVA_HOME_21_ARM64:-}" /usr/lib/jvm/temurin-21-jdk-* /usr/lib/jvm/java-21-*; do
                if [ -x "$d/bin/java" ]; then export JAVA_HOME="$d"; break; fi
              done
              echo "JAVA_HOME=$JAVA_HOME"; "$JAVA_HOME/bin/java" -version
              ./gradlew --no-daemon integrationTest
            report:
              type: junit
              paths:
                - "build/test-results/integrationTest/*.xml"
        - id: image
          name: Build and Push Image
          template:
            uses: buildAndPushToHAR
            with:
              registry: <+project.identifier.toLowerCase().replace("_", "-")>-globalcorp
              package_name: globalcorp-retail
              tags:
                - <+pipeline.sequenceId>
                - latest
              caching: true
        - id: image_ref
          name: Record Image Reference
          run:
            shell: sh
            env:
              SLUG: <+project.identifier.toLowerCase().replace("_", "-")>
              TAG: <+pipeline.sequenceId>
            # The supply-chain steps take registry/image:tag as one value, and a value holding two
            # expressions isn't resolved, so it is built once here and read as a step output.
            script: |
              IMAGE="$SLUG-globalcorp/globalcorp-retail:$TAG"
              echo "IMAGE=$IMAGE"
            output:
              - name: IMAGE
        - id: image_scan
          name: Image Scan
          template:
            uses: aquaTrivyStep
            with:
              type: container
              container_type: harness
              harness_registry: <+project.identifier.toLowerCase().replace("_", "-")>-globalcorp
              image_path: globalcorp-retail
              container_tag: <+pipeline.sequenceId>
              # Fail on critical vulnerabilities that have a fix. Trivy leaves out findings with no
              # fix yet, such as the disputed glibc CVE in Debian base images.
              cli_flags: --ignore-unfixed
              severity: critical
        - id: provenance
          name: SLSA Provenance
          template:
            uses: slsaGenerationStep
            with:
              source: artifact-registry
              provider: har
              artifact_registry: <+pipeline.stages.build.steps.image_ref.output.outputVariables.IMAGE>
              attest_slsa: true
              attest_with: Keyless
              keyless_type: harness
        - id: sign
          name: Sign Image
          template:
            uses: artifactSigningStep
            with:
              source: artifact-registry
              provider: har
              artifact_registry: <+pipeline.stages.build.steps.image_ref.output.outputVariables.IMAGE>
              sign_with: Keyless
              keyless_type: harness
        # SBOM runs last: it exports a `type` output that later steps would inherit as an
        # environment variable, which the provenance and signing plugins misread.
        - id: sbom
          name: Generate SBOM
          template:
            uses: sbomOrchestrationStep
            with:
              mode: generation
              tool: Syft
              format: spdx-json
              source: artifact-registry
              provider: har
              artifact_registry: <+pipeline.stages.build.steps.image_ref.output.outputVariables.IMAGE>
              attest: true
              attest_type: Keyless
              keyless_type: harness
        - id: chart
          name: Package and Push Chart
          run:
            container:
              connector: org.dockerhub
              image: alpine/k8s:1.31.4
            shell: sh
            env:
              HAR_USER: <+runtime.har.username>
              HAR_TOKEN: <+runtime.har.token>
              REGISTRY: pkg.harness.io/<+account.identifier.toLowerCase()>
              SLUG: <+project.identifier.toLowerCase().replace("_", "-")>
              TAG: <+pipeline.sequenceId>
              VERSION: ${{inputs.chart_version}}
            # The chart is packaged with this run's image baked in, so the Deploy stage needs only the chart version.
            script: |
              set -e
              IMAGE="$REGISTRY/$SLUG-globalcorp/globalcorp-retail:$TAG"
              yq -i ".image.ref = \"$IMAGE\" | .image.tag = \"$TAG\"" chart/retail/values.yaml
              helm package chart/retail --version "$VERSION" --app-version "$TAG"
              echo "$HAR_TOKEN" | helm registry login pkg.harness.io -u "$HAR_USER" --password-stdin
              helm push "globalcorp-retail-$VERSION.tgz" "oci://$REGISTRY/$SLUG-globalcorp-charts"
              echo "Pushed globalcorp-retail $VERSION with $IMAGE"

    - id: deploy
      name: Deploy
      clone:
        enabled: false
      runtime:
        kubernetes:
          connector: org.globalcorp_cluster
          namespace: <+variable.org.deploy_runner_namespace>
      service:
        items:
          - id: org.retail
      environment:
        items:
          - id: org.dev
            deploy-to: globalcorp_cluster
      # Only an image this pipeline signed is deployed.
      steps:
        - id: verify
          name: Verify Image Signature
          template:
            uses: artifactVerificationStep
            with:
              source: artifact-registry
              provider: har
              artifact_registry: <+pipeline.stages.build.steps.image_ref.output.outputVariables.IMAGE>
              verify_with: Keyless
              keyless_type: harness
        - id: rollingDeploy
          name: Rolling Deploy
          template:
            uses: k8sRollingDeployStep
            with:
              # The infrastructure's namespace can't call methods, so the slug is computed here.
              namespace: <+project.identifier.toLowerCase().replace("_", "-")>-<+service.identifier>
          timeout: 10m
        - id: smoke
          name: Smoke Test
          run:
            container:
              connector: org.dockerhub
              image: alpine/k8s:1.31.4
            shell: sh
            env:
              URL: http://globalcorp-retail.<+project.identifier.toLowerCase().replace("_", "-")>-retail.svc.cluster.local:8080
              READY_PATH: /health/ready
            # Runs in the cluster, so it reaches the service by its in-cluster address.
            script: |
              set -e
              curl -fsS "$URL$READY_PATH"; echo
              curl -fsS "$URL/" | head -c 300; echo
      rollback:
        - id: rollingRollback
          name: Rolling Rollback
          template:
            uses: k8sRollingRollbackStep
            with:
              namespace: <+project.identifier.toLowerCase().replace("_", "-")>-<+service.identifier>
          timeout: 10m
      on-failure:
        - action: stage-rollback
          errors:
            - all
```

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
