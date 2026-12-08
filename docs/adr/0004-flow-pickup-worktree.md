# 0004. Pickup builds in its own git worktree

Status: accepted (issue #64)

## Context

Pickup built in the checkout it ran from. It skipped a run whenever that checkout had uncommitted files, even ones no build had left, and its build agents switched the branch under whoever was working there.

## Decision

Pickup builds and verifies each card in a git worktree, `.claude/worktrees/flow-N`, made by `worktree.sh`. The checkout's state no longer stops a run. A dead build is now found by its dirty worktree or its stale `building` card.

- **Location.** Inside the repo, so agents can work there without leaving the session's folders. `worktree.sh` ignores it through `.git/info/exclude`, so nothing is committed.
- **Plain `git worktree`,** not Claude Code's agent isolation: other harnesses run the flow, and the verify agent needs the build's path.
- **Removal.** When the build ends without a PR, and when the verify agent reports. Each run with no agent still running also sweeps every worktree that holds no work, even when it then skips, and a done issue's even with leftover files, since its work is merged.
- **Kept.** Uncommitted work, or a commit on no branch, on an unfinished issue is never deleted. A later build of that card reuses the worktree.
- **Router builds** (`/flow`) stay in the checkout: someone is there to see them.

## Consequences

- A worktree is a fresh checkout. Untracked setup (`.env`, installed dependencies) isn't there; a build that needs it ends `blocked`.
- Review skills that run in a forked agent start in the main checkout, so they get the PR number. `go-review` then skips its mutation probe on pickup's PRs.
- Git allows a branch in one worktree only. A kept worktree must be removed before the branch can be checked out elsewhere.
- The sweep assumes one pickup loop per clone: a second one could remove a clean worktree the first is using.
