# 0011. The verify agent never approves a head it pushed; its record comes before its gate

Status: accepted (issue #95); amends [0001](0001-flow-verify-agent.md)

## Context

[ADR 0001](0001-flow-verify-agent.md) had the verify agent fix its own findings, push, and set `flow/review` on the head it had just written, so a review needed no second agent. On PR #93 the auto-mode classifier denied that status call twice ("Undermining Oversight", no further reason). Each time the PR comment and body update sitting in the same batch were lost, and the agent could not say what to do next. A nit left unfixed also made `success` impossible ("every finding fixed"), so the rounds could not end.

## Decision

- **The approver is never the author.** The reviewer pushes nothing for review findings. With findings to fix it sets `failure` and reports; the router's "Fix the failing exit item" starts a fixer (`flow:implement` on the PR's branch), then a fresh verify agent reviews the new head. No agent sets `success` on a head it pushed.
- **A CI fix is reviewed by a fresh agent.** The verify agent still watches CI and fixes a failing check, but it sets nothing on the head it pushed: it reports that the head needs a fresh review.
- **Nits don't block.** An unfixed nit with its reason recorded no longer stops `success`, as `medium`, `low` and `unknown` scan findings already did not. `important` or worse, an unmet acceptance criterion or a finding needing a decision still set `failure`.
- **The record comes before the gate.** The PR body update and the review are separate calls made before the status call, so a denied status loses nothing.
- **The record is a GitHub review, `COMMENT` only (#94).** A review shows under the PR's Reviews and can carry inline comments, so a clean round says what was checked. It is never an approval: `flow/review` is the gate, and an agent approving through the maintainer's login would be the self-approval this ADR removes. Its body starts with an AI banner so `retro.sh`, which reads reviews as human evidence, skips it.
- **A denial is reported, not worked around.** The agent stops and reports the exact command, the denial's text verbatim and the human's next step (set `flow/review` themselves, or start a fresh review). It never rephrases, splits or retries the call.
- **Both loops are bounded.** The router starts at most 3 fixers for a PR, counted by the PR's reviews headed `Independent review of`: with 4 or more and the latest still `failure`, it reports for the human. Pickup runs the same loop for a `verifying` PR left in `failure`.
- **The attempt limit counts CI fixes only.** Each CI fix is recorded as a `ci · <check>: description · fix pushed` bullet in `## Review findings`; with 3 or more, the next failing check sets `failure` naming it. The bullets carry the count across fresh agents.

## Why this replaces 0001's single writer

0001 chose one agent for review and CI so two agents would not race on pushes. That still holds: the reviewer and any fixer never run at once, because the router starts the next one only when the previous one has reported. What 0001 gave up was independence at the one moment it matters: the agent that approves a head should not have written it. The cost is one more agent round per fix.

## Consequences

- A review that finds fixable issues ends in `failure` until a fixer pushes and a fresh review passes; more rounds, no self-approved head.
- A denied status call leaves the comment and the body update in place, and the report says what the human can do.
- `retro.sh` reads the `ci ·` bullets like any other bullet in the section.
