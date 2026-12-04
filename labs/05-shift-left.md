Finding a problem in the pipeline costs minutes, and finding it in production costs a lot more.
In this lab you add three security scans to the Build stage, then watch one of them stop a leaked
secret from ever reaching your registry.

## Add the scans

Replace the pipeline YAML with this, and save:

```yaml title="globalcorp-retail pipeline"
pipeline:
  id: globalcorp_retail
  name: globalcorp-retail
  description: Scan, test, build and deploy Globalcorp Retail into <project>-retail on the shared cluster.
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

Three steps are new:

| Step | Scanner | Looks for | Fails the build on |
| --- | --- | --- | --- |
| **Secret Scan** | Gitleaks | Passwords, keys and tokens committed to the code | `medium` and above |
| **Code Scan** | Semgrep | Risky code patterns (static analysis) | `critical` |
| **Image Scan** | Aqua Trivy | Known vulnerabilities in the image's operating system and libraries | `critical`, when a fix exists |

The two code scans run before the tests, so a problem is reported before any time goes into
building. The image scan runs on the image the build just pushed.

## Run it and read the results

Run the pipeline. When the Build stage is done, open the run's **Security Tests** tab.

:::success It worked if
The run is green, and **Security Tests** lists findings from Semgrep and Trivy, mostly high and
medium. None is critical, so they're reported without stopping the build. Open one to see where it
is and how to fix it.
:::

:::note Each scanner has its own threshold
A real team sets the threshold its policy calls for, and tightens it as old findings are fixed.
Gitleaks is strict here because a committed secret is never acceptable: it rates a hardcoded token
`medium`, and anything it finds stops the build.

The image scan passes `--ignore-unfixed` to Trivy, which leaves out vulnerabilities that have no
fix yet. Those are often in the base image's system libraries, and blocking on them would stop every
build with nothing anyone could do. A critical that *has* a fix stops the build until you take it.
Track the unfixed ones separately, for example by rebuilding when the base image is updated.
:::

## Break the build: leak a secret

1. In **Code Repository**, open **globalcorp-retail** and create a branch named `leak-test` from `main`.
2. On that branch, create a new file `src/main/kotlin/com/globalcorp/retail/Leak.kt` with this
   content, and commit it to `leak-test`:

   ```kotlin title="Leak.kt"
   package com.globalcorp.retail

   // Someone pasted a real token "just for now".
   const val GITHUB_TOKEN = "ghp_R8uWm2KqZp4LxV7nT1sYcD9fH3jB6aE0gN5o"
   ```

3. Run the pipeline with **branch** set to `leak-test`.

:::success It worked if
The **Secret Scan** step fails, with Gitleaks naming `Leak.kt` and the line, and nothing after it
runs: no image is built or pushed, and nothing is deployed.
:::

4. Delete `Leak.kt` from the `leak-test` branch, commit, and run on `leak-test` again. **It still
   fails.** Gitleaks scans the branch's history, and the token is still in the commit that added it.

That's the real lesson: once a secret is committed, it's leaked, and deleting the file doesn't take
it back. The fix is to revoke the secret, and keep the commit out of `main`.

5. Delete the `leak-test` branch, and run the pipeline on `main`. The token never reached `main`, so
   the build is green.

:::tip This token is fake
It has the shape of a GitHub token, but GitHub never issued it, so there's nothing to revoke here.
A real one would need revoking at GitHub the moment it was committed.
:::
