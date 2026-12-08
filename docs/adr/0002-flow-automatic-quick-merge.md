# 0002. A repo can let flow merge quick-merge PRs without asking

Status: accepted (issue #52)

## Context

The merge gate is human. For a PR that passes [quick merge](../../plugins/flow/skills/flow/references/quick-merge.md) (awaiting merge, small blast radius, two-way door), the router offers "Merge PR #M (Recommended)" and merges only on the human's pick. In a repo where those PRs are routine, the pick adds a wait, often hours, and no check the checklists don't already run. `/flow pickup` never merged at all.

## Decision

A repo opts in with the line `flow quick merge: automatic` in its AGENTS.md or CLAUDE.md. `/flow:init` asks the question and writes the line only after a second yes. Without the line the mode is `suggest`, the old behavior.

With `automatic`, the line is the human's standing yes for PRs that pass quick merge. `/flow #N`, `/flow` with no issue and `/flow pickup` merge such a PR with `quick-merge.sh --merge --announce M`, without asking. That re-runs every check on the current head and refuses if any fails or if the mode isn't automatic. Every PR that needs review still waits for the human.

### Why a line in the steering file

It is in the repo, reviewed like any other change, and read by every session and every agent without a new config file. It counts only once merged: `quick-merge.sh` reads it from the PR's base branch, so a PR can't switch on its own merge. The router gets the mode from the output it already reads to decide.

### Why at once, with a comment

A delay adds a timer to an unattended flow for no extra check. Instead each automatic merge is announced: a PR comment `Merged automatically by flow: … on <head sha>. Revert: <command>.`, with the revert command for the merge method used, and the run's report names the PR and its merge commit. A merge the human picks gets no comment.

### Why not GitHub's auto-merge

`gh pr merge --auto` merges whatever head is current once GitHub's required checks pass, without flow's checklists. Flow still never uses it.

## Consequences

- The merge gate is no longer human for every PR in an opted-in repo, only for those that fail a quick-merge check. A checklist gap now merges without a human look, so the checklists carry more weight.
- Pickup merges before its guards, so the `awaiting-merge` WIP limit counts only what's left for the human.
- Removing the line from the default branch returns the repo to `suggest` at the next run.
