# 0003. A repo can name an external command for the independent review

Status: accepted (issue #51)

## Context

The [verify agent](../../plugins/flow/skills/flow/references/verify-agent.md) reviews with `andboson:go-review` or `code-review`, on the session's own model. A session on a small local model reviews with that same model. A stronger outside reviewer would catch more without moving the whole build to it.

## Decision

The line `flow review command: <command>` in AGENTS.md, on the PR's base branch, replaces the built-in review in every harness. `review.sh` pipes the agent brief and the PR diff to the command, which prints `severity · description` lines or `None.`. The verify agent still fixes the findings, sets `flow/review` and runs the CI loop.

- **Replaces, not adds.** Two reviews cost twice, and the weak one is what the repo is opting out of.
- **Review only.** The command gets a prompt and returns text, so any CLI works: `claude -p`, `codex exec`, `omp -p`.
- **No fallback.** A command that fails, runs past 10 minutes, or prints neither a finding nor `None.` sets `flow/review` to `failure`. A silent fallback would pass off the weak review as the strong one.
- **Base branch only.** A PR can't name the command that reviews it.
- **Diff of the checked-out head,** not `gh pr diff`: GitHub's PR head can lag a fresh push, and `success` would land on a diff the command never saw.

## Consequences

- go-review's mutation probe doesn't run when a command is set. Accepted loss.
- The line makes the verify agent run a command the repo supplies, with the user's permissions, in a shell. Whoever can merge to the base branch decides what runs on every machine that verifies a PR there.
- The command runs in the checkout of the PR branch. A reviewer that reads project files or settings reads the PR's version of them, and a command given as a relative path runs the PR's copy. Name a command on `PATH`.
- The brief and the diff are sent to whatever the command talks to.
- Quick merge doesn't treat a change to the line as needing review.
