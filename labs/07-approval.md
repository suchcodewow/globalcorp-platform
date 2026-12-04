Automation gets a change ready. A person can still decide when it ships. Add a manual approval to
the Deploy stage, after the signature check and before the rollout.

## Add the approval

Replace the pipeline YAML with this, and save. This is the finished pipeline, the same one that's in
`.harness/pipelines/retail.yaml`:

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
      # Only an image this pipeline signed is deployed, and only after someone approves it.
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
        - id: approve
          name: Approve Deploy
          approval:
            uses: harness
            with:
              message: Deploy globalcorp-retail build <+pipeline.sequenceId>?
              user-groups:
                - _project_all_users
              approvers-min-count: 1
          timeout: 30m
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

The new **Approve Deploy** step pauses the run and asks the project's users to approve it:

- `user-groups: [_project_all_users]` lets anyone in your project approve. A real team would name
  its release managers.
- `approvers-min-count: 1` asks for one approval.
- `timeout: 30m` rejects the deploy if nobody answers in 30 minutes.

## Run it

1. Run the pipeline. When the Deploy stage reaches **Approve Deploy**, the run waits.
2. Open the waiting step. It shows the message, with this run's number in it.
3. Approve it, and add a comment saying why.

:::success It worked if
The rollout and smoke test run after your approval, and the approval step records who approved it,
when, and the comment. Every deploy now leaves that trail.
:::

## Try it: reject one

Run it again and **reject** at the approval. The Deploy stage stops, and the version from your last
run keeps serving. A rejected deploy changes nothing.

:::note The order is deliberate
Approval comes after the signature check, so the approver is only ever asked about an image that's
already proven to be one your pipeline built.
:::
