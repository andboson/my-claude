---
name: implement
description: Builds a tracker issue test-first from its agent brief, reviews it when run standalone, and hands it over as a pull request ready for review, keeping the repo's board in step. Use when asked to implement or pick up a tracker issue by number (#N).
metadata:
  credits:
    - source: the implement skill (mattpocock/skills)
      author: Matt Pocock
      organisation: AI Hero
---

# Implement

The **agent brief** comment on the issue is the contract; the issue body is context. No brief: say the issue isn't ready, name `/flow:triage #N`, and stop. [The flow](../flow/SKILL.md#the-flow) defines the board and which steps run without asking. Move cards with `../flow/scripts/move.sh N "<column>"`, relative to this skill's directory. A skill name that isn't found: [skill names](../flow/references/skill-names.md).

1. **Start.** Read the issue with `../flow/scripts/issue.sh N` (body and every comment, cached) and state its title. Move the card to the building column; started by `/flow` as its subagent, the router already did: skip the move. Through `andboson:pr` (Skill tool, [once per agent](../flow/SKILL.md#rules)): when the issue already has a branch (its open PR's head, or the one a `Blocked:` comment names), check it out, pull it and continue there, reusing its PR (another worktree under `.claude/worktrees/` holds it: `../flow/scripts/worktree.sh remove N` first; it refuses → [Blocked](#blocked), naming the path). Otherwise fetch and create a new branch with `git switch --no-track -c <branch> origin/<default branch>` (never switch to the default branch: another worktree may hold it), named for the issue (`fix/23-short-slug`, `feat/...`), with no upstream set until the first push.
2. **Build.** A brief with a `**Where to start (hints, may be stale):**` line: read those files first, and check that each named symbol still lives there before relying on it. A hint that's wrong never blocks: search for it by name and carry on. Then, when the brief's **Key interfaces** section names seams, call the Skill tool with `mattpocock-skills:tdd`, one acceptance criterion at a time, at those seams. With no such section, or one that says documentation only, skip `tdd`: make each change, then check its acceptance criterion directly (the doc reads right, links resolve). Typecheck and run single test files as you go; the full suite and the repo's lint once at the end. Run every test, build and lint command non-interactively (no watch mode) under a time limit (`timeout 600 <cmd>`, or the runner's own flag such as `go test -timeout 10m` where `timeout` is missing); a timeout counts as a failed attempt. Write the CHANGELOG or ADR the brief asks for.
3. **Review.** Started by `/flow` as its subagent: skip this step and load no review skill; the verify agent reviews the PR independently. Otherwise review the diff against the brief: every acceptance criterion met and tested, nothing outside "Out of scope". For Go, call the Skill tool with `andboson:go-review`; otherwise `code-review`. Fix what it finds. Keep a list of every finding it raised, with its severity and what you did: fixed, or not fixed and why.
4. **Hand over.** All of this with the `andboson:pr` rules [already loaded](../flow/SKILL.md#rules) (plain `git`/`gh` if it was refused). Commit. Then, as the flow's authorization allows: push, and unless the branch already has one, open a PR **ready for review** (never a draft) against the default branch with `Closes #N`, the brief's acceptance criteria as a checklist, and a `## Review findings` section (`andboson:pr` writes the body; pass it the findings). The section has one bullet per finding from step 3, `severity · description · fixed` or `severity · description · not fixed: reason`, or the single line `None.` when the review raised nothing. Started by `/flow` as its subagent: the `## Review findings` heading with nothing under it and a blank line before the next heading, for the verify agent to fill; tell `andboson:pr` to keep it despite its no-empty-sections rule. Never leave the section out, since `flow:retro` reads it. Reusing a PR: add this round's findings to its section. Where the repo's `CLAUDE.md` forbids it, stop after the commit and say what's left.
5. **Verify.** Started by `/flow` as its subagent: skip this step and report the PR; the router starts the verify agent. Otherwise start the [verify agent](../flow/references/verify-agent.md) on the PR, then tell the user: "An agent is reviewing PR #M independently and then watching its CI. It sets the `flow/review` status and fixes a failing check (up to 3 CI fixes). Review findings it leaves for a fixer: it reports when the PR is reviewed and green, or what still needs one, and `/flow #N` starts the fixer."

Done when every acceptance criterion has a passing test, the full suite and lint are green, and the work is committed, and pushed with an open PR and a verify agent running where allowed.

Out-of-scope findings go in the PR body as follow-ups, not into the diff.

## Blocked

Run directly with the human present, ask them first and mark the issue blocked only if the answer can't come now. Started by `/flow`, never ask: mark it blocked. Do so when:
- the brief leaves a question open that a maintainer could answer either way;
- something outside the diff stops you (missing access, a broken dependency, a failing test you didn't cause);
- you're looping: 3 failed attempts at the same acceptance criterion or test, or the same error back twice after a fix.

To mark it: push what you have to the branch (no PR), post one issue comment headed `Blocked:` with the question or what failed, what you tried, and the branch and its last commit; add the `needs-info` label. Leave the card where it is: the next `/flow` reads `blocked` from the label and moves it. Then stop and report the same. Never guess past a blocker.
