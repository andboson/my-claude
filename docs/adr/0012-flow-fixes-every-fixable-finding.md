# 0012. The flow fixes every fixable review finding unasked and ends on a stated result

Status: accepted; amends [0011](0011-flow-verify-agent-self-healing.md)

## Context

On mock-server PR #60 the verify agent left two findings (`minor`, `nit`) as inline review comments and set `flow/review` to `success`, because 0011 let unfixed nits pass. Nobody fixed them, so the PR sat open with unresolved comments. Separately, `quick-merge.sh` failed "merging triggers no release or tag" on a `push: true` job input in a release-only workflow, so no merge was offered. The run then ended without saying whether the PR was merged or why it stopped.

## Decision

- **Fixable findings block `success`.** Only a finding that needs a decision, or a non-blocking scan finding, may stay `not fixed`. Nits are fixable. The router starts a fixer for them without asking; the cap of 3 fixers still bounds the loop.
- **A run that leaves a PR ends on a `Result:` line:** `merged <sha>`, or `stopped, PR #M open: <reason>` (failing item, fixer cap, denied call, decision needed).
- **The release check reads only the workflow's top-level `on:` block**, so a job's `push: true` is no trigger.

## Consequences

- A nit costs one more fixer and review round; 0011's "rounds could not end" is answered by its fixer cap, plus this: after 2 fixer rounds, nits alone no longer set `failure`, so fresh nits can't hold a PR past the cap.
