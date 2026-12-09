# 0001. Flow PRs get an independent verify agent, gated by a `flow/review` commit status

Status: accepted (issue #28); the reviewer no longer fixes its own findings, see [0011](0011-flow-verify-agent-self-healing.md), which amends it (amended by 0011)

## Context

The flow's only code review ran inside the build, in the agent that wrote the code. Once CI was green and no changes were requested, a PR was `awaiting-merge` and could pass quick merge, reviewed by its author alone. On PR #26 the build's self-review fixed 9 of 10 findings, and a separate review afterwards still found 3 important bugs.

## Decision

A background **verify agent** replaces the CI watcher. It reads only the agent brief and the PR diff, reviews, fixes its findings, pushes, appends them to the PR's `## Review findings` section, sets the commit status `flow/review` on the head, then runs the CI watcher's loop to green. `verifying` exits and `awaiting-merge` holds only with `flow/review` = `success` on the PR's current head, and `quick-merge.sh` checks the same.

### Why the reviewer fixes its own findings

Handing findings to a fresh build agent adds a round trip (a new agent, a new read of the brief and the diff) for fixes that are usually small and that the reviewer already understands. The reviewer stays independent of the build, which is the point: it never saw the build's chat. Findings that need a decision are not fixed: it sets `failure` and the human decides.

### Why it shares one agent with the CI loop

Only one agent may push to a branch at a time. Two background agents (reviewer and CI watcher) would race on pushes and on which head they checked. One agent doing review, then CI, has a single writer and an obvious order. Each CI fix it pushes moves the head, so it reviews that fix and sets `flow/review` again on the new head.

### Why the done signal is a commit status

A commit status is tied to a SHA. Any later push, by anyone, leaves the new head without `flow/review`, so an unreviewed change can't reach `awaiting-merge` on a stale approval; a label or a PR comment would need code to tell which head it covered. GitHub already includes statuses in the PR's `statusCheckRollup`, which `quick-merge.sh` reads, so the gate needs no new API call, and `board.sh`'s CI rollup already turns pending or failed reviews into a non-green PR.

## Consequences

- A PR whose head has no `flow/review` stays `verifying` even with green CI; `board.sh`'s rollup can't show a missing status, so the router checks it with `quick-merge.sh`.
- Pushing to a flow PR by hand sends it back to `verifying` until "Re-run review".
- `flow:implement` runs its own self-review only standalone (#32): started by `/flow`, it leaves the `## Review findings` heading empty and the verify agent's review is the only one, so the same diff isn't reviewed twice. Standalone, both sets of findings land in one section, the independent ones marked `independent review:`, which `retro.sh` reads unchanged; a section still empty at merge shows as `unparsed`, a PR merged without independent review.
