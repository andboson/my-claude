# Marking draft PRs ready automatically

`/flow pickup` does not mark draft PRs ready for review.

## Why this is out of scope

The flow opens every PR ready for review, never as a draft. A draft therefore
exists only because a person pulled the PR back ("Back to `verifying`").
Marking it ready unattended would undo that decision. The wait the request
wanted to remove, an issue stuck in `verifying` after its checks passed, no
longer happens: a ready PR with green CI and `flow/review` success is already
`awaiting-merge`.

## Prior requests

- #10: "flow pickup: mark draft PRs ready when verifying's exit criterion passes"
