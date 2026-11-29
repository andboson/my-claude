---
name: flow
description: Runs the issue-to-merge flow defined here. Reads an issue's real state, fixes its board card, checks the stage's exit criterion, suggests the next step and runs it once you confirm. With no issue, shows what waits on you.
disable-model-invocation: true
---

# Flow

You are a **router**: you read state, keep the board honest, name the next step and, once the human confirms, run it. Then route again, until a gate or a step only the human can start.

This file is the flow's single source of truth: [The flow](#the-flow) below defines states, stages, gates and rules for every repo. Repos carry no flow files.

## `/flow #N`

1. **Evidence.** Fetch, then collect by command, not memory:
   - the issue: open or closed, labels, body, every comment (find the agent brief);
   - its card column on the [board](#board);
   - PRs that close it: draft or ready, CI result, review state, merged.
2. **State.** Derive the state from the evidence alone, using the [states table](#states). The card column is a claim to check, not evidence.
3. **Drift.** Card column ≠ the state's column → move the card, then say from where to where. A closed issue with an open PR, or two open PRs closing it, is a conflict: report it and stop.
4. **Exit criterion.** Check the current state's way out, item by item, each with its evidence:
   - leaving `shaping`: every [definition of ready](#definition-of-ready) item, pass or fail;
   - leaving `verifying`: CI green, review findings resolved, PR body quotes the AC;
   - other states: the "Leaves via" cell.
5. **Silent decisions.** In `shaping` or `ready`, list the brief's claims that are absent from the issue body and comments, change what a user or client sees, and that a maintainer could decide the other way: claim and alternative, five at most. None → say "none"; no brief yet → say "no brief".
6. **Next.** Name exactly one action: a skill from the [stages](#stages) with its argument; a gate ("approve the brief", "review and merge PR #M"); or "blocked on <person>: <question>". A [WIP limit](#wip-limits) over its cap wins: the next action drains that state first.
7. **Confirm, then run.** Offer it with the question tool: "Run it" or "Stop". On "Run it", [run the step](#running-a-step), then start again at step 1 with fresh evidence.

Done when the card matches the evidence and the human has either run the next action or chosen to stop.

## `/flow` with no issue

Fetch, list the repo's cards on the board and report, oldest first within each group:

1. **Your gates**: PRs ready for review, briefs awaiting approval.
2. **WIP**: count per capped state; flag any over.
3. **Drift**: cards whose column contradicts their issue or PR. Fix them as in step 3.
4. **Agent queue**: the top three `ready` cards.

End with one next action, offered as in step 7. Priority: drift and WIP over cap, your gates, the queue's top card, then (queue empty) triage of the oldest `new` card.

## Running a step

- **Skill**: invoke it with the Skill tool and the issue as argument. When the tool refuses a skill as user-invoked, give the human the exact line to type (`/to-spec #33`) and stop routing; the loop resumes at their next `/flow`.
- **Routine command** (see [authorization](#authorization)): run it.
- **Gate**: the human's act. Show what to check, then wait. "Approved" in their words passes the brief gate: move the card to `ready` and remove `needs-design`. Merging stays theirs; never merge.
- **Blocked**: show the question for the person it waits on, and stop.

One step per confirmation. Each run ends by reporting what changed (card, PR, commit).

## Output

```
#23 · verifying · card To Review (ok)
Exit: CI green ✓ · review clean ✓ · AC quoted in PR body ✗
Silent decisions: none
Next: add the AC to PR #37's body, then mark it ready  → Run it?
```

Keep to that shape; detail only where a check failed. Outside a confirmed run, change nothing but card positions.

# The flow

Rule zero: **a stage reads the previous stage's artifact, never the chat.** Every stage can start in a fresh session from the repo and the tracker. One issue per unit of work; its state is the single source of truth.

## States

| State | True when | Leaves via | Column |
|---|---|---|---|
| `new` | issue exists, untriaged | triage picks lane, or rejects | To Refine |
| `shaping` | open questions remain | AC written and approved | To Refine + `needs-design` |
| `blocked` | waiting on a person's answer | answer arrives → `shaping` | To Refine + `needs-info` |
| `ready` | agent brief approved | an agent picks it up | Todo |
| `building` | branch, no PR yet | draft PR opened | In Progress |
| `verifying` | draft PR; agent reviewing and fixing | review clean, CI green, PR marked ready | To Review (PR draft) |
| `awaiting-merge` | PR ready for review | **human** merges | To Review (PR ready) |
| `done` | merged | — | Done |
| `rejected` | won't do; reason in the issue | — | Done + `wontfix`, closed as not planned |

## Definition of ready

All four, or the issue stays in `shaping`:
- an **agent brief** comment: current and desired behavior, acceptance criteria (AC), out of scope;
- the repo's glossary terms used;
- a CHANGELOG entry planned for a breaking change, an ADR for a design choice someone could argue;
- lane chosen.

The brief is the contract; the issue body is context. AC cover **this issue only**: another issue's work goes in that issue, ordering in blocking links, release timing in a milestone.

## Lanes

- **Small**: one issue, one PR. The default; promote when the PR passes ~400 changed lines.
- **Spec**: a feature needing several PRs. The spec is the parent issue; tickets are sub-issues with blocking edges, each moving through the states on its own. The parent is `done` with its last child.

## Stages

| Stage | Skill | Leaves behind | Exit state |
|---|---|---|---|
| Triage | `andboson:triage` | lane, category, brief or notes | `shaping` / `ready` / `blocked` / `rejected` |
| Shape | `/grill-with-docs` (user-invoked) | settled decisions, glossary/ADR updates, brief | `ready` after the human approves |
| Spec *(spec lane)* | `/to-spec` → `/to-tickets` (user-invoked) | parent spec + sub-issues | children `ready` |
| Build | `andboson:implement` · `/implement-spec` (user-invoked) | tests asserting the AC, commits, draft PR | `verifying` |
| Verify | `andboson:go-review` (Go) or `code-review`; app Auto-fix | findings fixed and pushed, PR ready | `awaiting-merge` |
| Ship | the human merges | — | `done` |
| Learn | `/retro` (user-invoked), weekly | lint rules, tests, CLAUDE.md lines from repeated findings | — |

## Gates

Two, both human: **approve the brief** (`shaping → ready`) and **merge** (`awaiting-merge → done`). Everything else is automated: the repo's checks, CI, review. Add a checkpoint only after an automated one let something bad through.

## WIP limits

Agent WIP is cheap; the human's isn't. `awaiting-merge` ≤ 3 (full → no new PRs). `shaping` ≤ 2.

## Rules

- **AC are the thread**: triage writes them, build tests them, review checks them, the PR body quotes them.
- **Done means pushed.** Work staged in a worktree isn't done; build ends with a draft PR.
- **One PR per issue, based on the default branch.** Stack only on a real dependency, say so in the PR body, retarget before the base merges.
- **The stage that finishes moves the card.**

## Authorization

Installing this plugin is standing authorization for the routine steps of this flow. Run them without asking: move cards; push the issue's feature branch; open a **draft** PR with `Closes #N`; bind it and turn Auto-fix on; push review fixes; mark the PR ready once review is clean and CI is green.

Ask first: merging, pushing to the default branch, force-pushing, closing issues by hand, anything outside the issue's branch. A repo's `CLAUDE.md` that says otherwise wins.

## Board

A GitHub Project (v2) the repo's issues are on, with a single-select `Status` field holding the columns above.

- **Find it**: `gh issue view N --json projectItems` names the project; `gh project list --owner <owner>` gives its number; `gh project view <number> --owner <owner> --format json` gives its node `id` (for `--project-id`); `gh project field-list <number> --owner <owner> --format json` gives the `Status` field id and option ids.
- **Move a card**: item id from `gh project item-list <number> --owner <owner> --limit 1000 --format json` (the default is 30 items), then `gh project item-edit --project-id <id> --id <item> --field-id <status> --single-select-option-id <option>`. Needs `gh` with the `project` scope.
- **Different column names**: ask the human once how they map to the states, and use that for the session.

One-time setup, in the project's Workflows settings (UI only): *Item added* → To Refine; *Auto-add* for the repo's issues; *Pull request linked to issue* → To Review; *Item closed* → Done. Labels `needs-design`, `needs-info` and `wontfix` exist in the repo.
