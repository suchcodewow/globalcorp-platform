Your first pipeline has a single **Build** stage. It runs on Harness Cloud, so there's no build
machine to set up. It runs retail's tests, builds the container image, and publishes the image and
the Helm chart to your registries.

## Create the pipeline

1. [Open your project]({{projectUrl}}) and go to **Pipelines**.
2. Create a new pipeline named `globalcorp-retail`, stored **inline** in Harness.
3. Switch the editor to **YAML**, select everything in it, and replace it with this:

```yaml title="globalcorp-retail pipeline"
pipeline:
  id: globalcorp_retail
  name: globalcorp-retail
  description: Test and build Globalcorp Retail, and publish its image and chart.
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
```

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
