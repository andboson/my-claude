# 0013. The external review command adds to the built-in review

Status: accepted; amends [0003](0003-flow-external-review-command.md)

## Context

0003 let a repo's command replace the built-in review, for a stronger outside reviewer. Replacing loses what only the built-in review has: the review skills, the checkout and go-review's mutation probe. A reviewer that gets just the brief and the diff also reports false findings, such as a file "missing" that the diff doesn't show.

## Decision

- **Adds, not replaces.** The built-in review always runs. The command is a second opinion.
- **Its findings are claims.** The verify agent checks each against the checkout. Confirmed ones follow the usual gate ([0012](0012-flow-fixes-every-fixable-finding.md)). Dismissed ones are listed with a reason in the posted review, and don't fail it or start a fixer.
- **Flags come from `review.sh`.** A plain `omp` or `claude` command gets no tools, skills or saved session, so a repo names only the CLI and the model.
- The rest of 0003 holds: base branch only, an empty directory, and a failed command fails the review. (Superseded in part by [0014](0014-flow-settings-read-from-current-branch.md).)

## Consequences

- Every round costs two reviews. A repo that finds the second one never adds a real finding drops the setting: external-only findings are tagged `independent review (<name>)`.
- On a one-model-at-a-time server, a local reviewer swaps the session's model out and back each round.
- Any other CLI, and `omp` or `claude` behind a wrapper `review.sh` doesn't know, runs as written, tools and all.
- A diff too big for the reviewer's context, or an answer in the wrong format, fails the review with nothing for a fixer. Re-run the latter; for the former, merge by hand or change the reviewer.
