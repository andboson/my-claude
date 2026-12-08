# 0005. Pickup merges small-lane quick-merge PRs in suggest mode

Status: accepted (issue #70)

## Context

[ADR 0002](0002-flow-automatic-quick-merge.md) lets flow merge PRs that pass quick merge without asking, but only in a repo set to `flow quick merge: automatic`. In `suggest` mode, `/flow:pickup` merged nothing: a small-lane PR it built, reviewed and saw green waited hours for the human's "Merge PR #M", which adds no check the quick-merge checklists don't already run.

## Decision

Running pickup is the human's standing yes for PRs whose issue's agent brief chose the small lane. In either mode, pickup's step 1 merges such a PR when `quick-merge.sh M` gives `verdict: quick merge`, with `quick-merge.sh --merge --pickup M`. That re-runs every check on the current head, merges as `--announce` does, and posts the same "Merged automatically by flow" comment with the revert command; it skips only the mode check. A spec-lane or brief-less PR still merges only in automatic mode. `/flow` keeps asking in `suggest` mode.

### Why the small lane

A small-lane brief is one issue, one PR, with AC the human approved. Pickup only builds small-lane cards, so these are the PRs it produces. Spec work spans several PRs whose order the human may want to control.

### Why a flag, not a third mode

The yes comes from starting pickup, not from a repo setting, so the script takes it from its caller. Stopping the pickup loop withdraws it.

## Consequences

- In `suggest` mode the merge gate is no longer human for small-lane PRs that pass quick merge while pickup runs. A checklist gap merges without a human look.
- Each such merge is announced on the PR with its revert command, and pickup's report names the merge commit.
