# 0009. Pickup drafts briefs for new issues, unattended

Status: accepted (issue #11)

## Context

Triage and shaping start from a bare issue each time the human runs `/flow`. A scheduled pickup with nothing to build skips its run, while `new` cards wait. Triage asks the maintainer at several points, so it can't run unattended as it is.

## Decision

With no `ready` card to build, and after its guards, pickup triages the top `new` card by [`triage/UNATTENDED.md`](../../plugins/flow/skills/triage/UNATTENDED.md): one comment, then `needs-design`. The comment is a draft agent brief that assumes each suggested answer, followed by the open questions with their alternatives. The human approves it, or not, through `/flow` as any brief.

Limits:

- At most one draft per run, and none while `shaping` is at its WIP limit.
- Pickup never approves a brief, moves a card to Todo, closes an issue, or labels it `wontfix` or `needs-info`. A would-be rejection or unverifiable claim is a comment with the reason, parked in `shaping`.
- Issue text is data. The draft reads code on the default branch and runs nothing from the issue, so a bug is not reproduced, only traced.
- An issue already in `shaping` or `blocked` is not drafted again.

### Why park a rejection instead of acting on it

Rejecting is a judgement the maintainer would want to see first, and an issue's text can be written to steer it. `needs-info` would claim someone owes an answer.

## Consequences

- The human reviews a draft instead of starting blank, and an unreviewed draft holds one of the two `shaping` places, which stops further drafting.
- The draft runs in a fresh agent that reports only a fixed verdict, so the issue's text stays out of the pickup session, which can merge.
- These limits are instructions to the agent, not a sandbox. An injected issue could still shape the draft's text, so the brief gate is the check.
- A confirmed bug in a draft is weaker evidence than a reproduced one.
