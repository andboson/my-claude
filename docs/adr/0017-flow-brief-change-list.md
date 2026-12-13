# 0017: every brief gate shows what changed first

Status: accepted.

Before each ask to post or approve a brief, the flow lists how the brief changes the issue: description lines, then acceptance criteria added, removed or reworded. The rule lives in `plugins/flow/skills/flow/references/brief-changes.md`; triage's post asks and the router's gate link to it, and a "Revise brief" round ends at the next "Approve brief" ask, which shows it (via `shaping.md`).

- Why: after grilling or a revise round the maintainer saw the finished brief, or a link to it, and had to re-read it and compare with what they remembered (seen in the #110 and #111 shaping runs of 2026-12-13).
- Every ask rather than only after shaping: a brief with nothing to override shows no list, so the only cost of showing it everywhere is a rule that has no exceptions to remember. A brief written by another session (pickup's draft) reaches the router's gate with no shaping chat behind it, and is where the list helps most.
- The baseline is the issue body and the comments other than the brief being gated, so pickup's posted draft is not compared with itself. On a repeat ask the list compares with the last draft, so it holds only what that round changed.
- Shown with the ask only: the posted brief stays the one durable record, so no extra comment and no new section.
- The gate survives: the list informs the pick and never replaces it. Only an explicit pick posts or approves the brief.
- Nothing changed, or nothing to compare: no list and no empty heading.
- The rule is a file under `references/` because the router core is at its byte cap.
