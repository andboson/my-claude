# 0007. Flow stats read card history from the timeline and review times from the PR

Status: accepted (issue #12)

## Context

`/flow stats` needs the time an issue spent in each state. A card's `updatedAt` gives only its latest move. The issue timeline keeps every move (`ProjectV2ItemStatusChangedEvent`). But the columns can't time the review stages: `verifying` and `awaiting-merge` share To Review, and some cards go from In Progress to Done without entering it.

## Decision

- **Refining, ready, building** start at the first entry into To Refine, Todo and In Progress, from timeline events. Refining ends at the first entry into Todo, ready at the first entry into In Progress; building ends when the PR was opened.
- **Verifying and awaiting merge** use the PR: opened time, the earliest `flow/review` success on its head, merged time. The status comes from the REST list, which keeps the history; GraphQL returns only the latest status per context.
- The PR is the first merged one that closes the issue, so a reopened issue's later fix doesn't stretch `building`.
- An issue missing either end of a stage, or with the ends out of order, is left out of that stage.
- Nothing is stored: every run reads GitHub again.

## Consequences

- One extra call per merged PR in the window.
- A PR that gets a new commit after review is timed to the success on its merged head, so `verifying` includes the earlier rounds.
- An issue merged without `flow/review` has no figures for the last two stages.
- The column names are the flow's defaults; a renamed column leaves its stage empty.
