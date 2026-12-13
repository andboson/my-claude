# 0016: triage asks one question when Ready needs no decisions

Status: accepted.

When triage recommends Ready and has no silent decisions, it writes the brief first, shows it, and asks one question: Post brief (Recommended), Edit it, Shape it or Stop. Reject and Block stay reachable through "Other".

- Why: it asked "Where should #N go?" and then, after showing the brief, "Post this brief?". With nothing to decide that is one decision asked twice (seen on the mock-server session of 2026-12-12).
- The approval gate survives: the maintainer sees the whole brief and its acceptance criteria before answering, and only the Post brief pick posts it and moves the card to ready. Every other pick posts nothing.
- Not changed: a Shape, Block or Reject recommendation asks "Where should #N go?" and writes no brief first, so no draft is thrown away. With silent decisions the decisions and routing are asked together, then "Post this brief?" shows the brief those answers shaped. Pickup's unattended draft is untouched.
- Option B (keep both questions) was rejected: the second one added a keypress, not a check.
