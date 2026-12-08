# Quick merge

Paths like `scripts/…` are relative to the flow skill directory, one level up from this file.

In `awaiting-merge` only, `scripts/quick-merge.sh M` checks the ready PR against three fixed checklists and prints each item pass or fail, then a verdict:

- **Awaiting merge**: not a draft; no changes requested; at least one CI check reported, and every one passed (or skipped), none still running; `flow/review` is `success` on the head (missing, pending or failure fails it).
- **Small blast radius**, judged by what the PR touches, not its size: every changed file listed (printed only when it fails); no CI config (`.github/` and the like); no dependency manifest or lockfile; no migration files.
- **Two-way door**, a single revert undoes it: not a breaking change (no `!` type, no `BREAKING CHANGE` footer, no breaking CHANGELOG entry, and a diff gh can't read fails it); no data or schema migration; merging triggers no release or tag (no base-branch workflow that a merge can start, on push, pull_request or workflow_run, uses release tooling).

`verdict: quick merge` → "Merge PR #M (Recommended)" is the first choice. `verdict: needs review` → today's choices, and the summary names the failing item. Picking "Merge PR #M" is the human passing the merge gate: run `scripts/quick-merge.sh --merge M`, which re-runs the checks, CI included, on the current head, refuses if any now fails, and merges that head with the first method the repo allows (merge commit, then squash, then rebase; never `--auto`). `scripts/quick-merge.test.sh` tests it. After the merge it moves the card of each issue the PR closes to Done itself (`#N → Done`, or a warning that leaves the merge's exit status alone); a refused, failed or queued merge moves none. A warning on a board whose Done column has another name: move the card with `scripts/move.sh N "<that column>"`. A warning that #N is still open: the merge didn't close it, so its card stays; tell the human. Report the merge and route again.

**Mode.** The line `flow quick merge: automatic`, alone on its line in AGENTS.md or CLAUDE.md at the root of the PR's base branch, sets `mode: automatic`; a line only in the checkout or in the PR itself doesn't count; `/flow:init` offers to write it. Without it the mode is `suggest`: everything above. `scripts/quick-merge.sh M` prints the mode. With `mode: automatic` and `verdict: quick merge`, the line is the human's standing yes: run `scripts/quick-merge.sh --merge --announce M` without asking, in `/flow #N`, `/flow` with no issue and [pickup](../../pickup/SKILL.md). It merges as `--merge` does, refuses unless the mode is automatic, then comments on the PR `Merged automatically by flow: quick merge passed (awaiting merge, small blast radius, two-way door) on <head sha>. Revert: <revert command>.`, the revert matching the method used. Report the PR and the `merge commit:` it prints. A `needs review` verdict still waits for the human, and a merge the human picks posts no comment.

**Pickup.** Running [pickup](../../pickup/SKILL.md) is the human's standing yes for a PR whose issue's brief chose the small lane: in either mode, pickup merges such a PR on `verdict: quick merge` with `scripts/quick-merge.sh --merge --pickup M`, which merges and comments as `--announce` does without the mode check. `/flow` still asks in `suggest` mode.

Merging stays the human's: merge only on their pick of "Merge PR #M", or a PR that passes quick merge in automatic mode or, from pickup, from a small-lane brief; never otherwise.

After a merge the issue needs nothing more from the flow: merging closes it through `Closes #N` and `quick-merge.sh --merge` moves the card to Done, whatever the board's workflows are set to, so never tell the human to run `/flow` for the merged issue.
