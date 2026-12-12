# 0015: a local override for flow settings

Status: accepted. Refines [0014](0014-flow-settings-read-from-current-branch.md).

`review.sh` and `quick-merge.sh` read a setting from `andboson-flow/flow.yml` in the clone's git dir first, then from `.flow.yml` on the current branch.

- A key the local file sets (even to nothing) wins. Keys it leaves out fall through to the repo.
- The file is flat `key: value`, like `.flow.yml`. It is per machine and never in a PR.
- Why: a broken `review_command` (a model that doesn't exist here, a timeout too short for the local model) had to be fixed in the feature PR itself, and the reviewer then flagged that change as out of scope. The command is also machine-specific: the model that exists on one machine doesn't on another.
- It is safer than 0014's branch read: the command comes from the maintainer's own file, not from a PR. 0014's caveat still holds for the repo's `.flow.yml`.
- To set it: `printf 'review_command: omp --model x\nreview_timeout: 20\n' >"$(git rev-parse --git-common-dir)/andboson-flow/flow.yml"`.
