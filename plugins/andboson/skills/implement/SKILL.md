---
name: implement
description: Builds a tracker issue test-first from its agent brief, reviews it, and hands it over as a draft pull request, keeping the repo's board in step. Use when asked to implement or pick up an issue by number (#N) in a repo with a FLOW.md.
metadata:
  credits:
    - source: the implement skill (mattpocock/skills)
      author: Matt Pocock
      organisation: AI Hero
---

# Implement

The **agent brief** comment on the issue is the contract; the issue body is context. No brief: say the issue isn't ready, name `/andboson:triage #N`, and stop. The repo's `FLOW.md` and its board mapping say how to move the card; its `CLAUDE.md` says what runs without asking.

1. **Start.** Fetch the issue and state its title. Move the card to the building column. Work on a branch from the up-to-date default branch, named for the issue (`fix/23-short-slug`, `feat/...`), with no upstream set until the first push.
2. **Build.** Call the Skill tool with `mattpocock-skills:tdd`, one acceptance criterion at a time, at the seams the brief names. Typecheck and run single test files as you go; the full suite and the repo's lint once at the end. Write the CHANGELOG or ADR the brief asks for.
3. **Review.** Review the diff against the brief: every acceptance criterion met and tested, nothing outside "Out of scope". For Go, call the Skill tool with `andboson:go-review`; otherwise `code-review`. Fix what it finds.
4. **Hand over.** Commit. Then, as the repo's `CLAUDE.md` allows: push, open a **draft** PR against the default branch with `Closes #N` and the brief's acceptance criteria as a checklist (`andboson:pr` writes the body), and turn Auto-fix on. Where `CLAUDE.md` doesn't allow it, stop after the commit and say what's left.

Done when every acceptance criterion has a passing test, the full suite and lint are green, and the work is committed, and pushed with a draft PR where allowed.

Out-of-scope findings go in the PR body as follow-ups, not into the diff.
