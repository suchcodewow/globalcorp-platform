Now add a **Deploy** stage that rolls retail out to the shared Kubernetes cluster, into your own
namespace, and checks that the service answers.

## Add the Deploy stage

Open the `globalcorp-retail` pipeline, switch to **YAML**, replace everything with this, and save:

```yaml title="globalcorp-retail pipeline"
pipeline:
  id: globalcorp_retail
  name: globalcorp-retail
  description: Test, build and deploy Globalcorp Retail into <project>-retail on the shared cluster.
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
      steps:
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
