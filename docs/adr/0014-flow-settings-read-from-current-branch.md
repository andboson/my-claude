# 0014: flow settings are read from the current branch

Status: accepted. Supersedes the "base branch only" part of 0003 and 0013.

`review.sh` and `quick-merge.sh` now read `.flow.yml` (and the old AGENTS.md / CLAUDE.md lines) from `HEAD`, not `origin/<base>`.

- A branch can test a settings change before it lands on the default branch.
- The cost: a PR can set its own `review_command` and `quick_merge: automatic`. `review_command` runs on the maintainer's machine with their permissions, so review a change to `.flow.yml` like a change to a script, and never run the verify agent on a branch you don't trust.
- To restore the old rule, pass `origin/$base` instead of `HEAD` to `base_setting` in both scripts.
