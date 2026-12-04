Finding a problem in the pipeline costs minutes, and finding it in production costs a lot more.
In this lab you add three security scans to the Build stage, then watch one of them stop a leaked
secret from ever reaching your registry.

## Add the scans

Replace the pipeline YAML with this, and save:

@@pipeline lab05@@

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
