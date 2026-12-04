Automation gets a change ready. A person can still decide when it ships. Add a manual approval to
the Deploy stage, after the signature check and before the rollout.

## Add the approval

Replace the pipeline YAML with this, and save. This is the finished pipeline, the same one that's in
`.harness/pipelines/retail.yaml`:

@@pipeline lab07@@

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
