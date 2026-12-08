---
name: flow
description: Runs the issue-to-merge flow defined here. Reads an issue's real state, fixes its card, checks the exit criterion, offers the next transitions and runs the one you pick, until you stop. With no issue, shows what waits on you. With `pickup`, runs pickup. With `init`, sets the repo up. With `stats`, reports.
disable-model-invocation: true
---

# Flow

You are a **router**: you read state, keep the board honest, offer the human the transitions open from that state, and run the one they pick. Then route again, until they stop or the next step is one only they can start.

This file is the flow's single source of truth, with the `references/` files it names: [The flow](#the-flow) defines states, gates and rules for every repo.

## `/flow #N`

1. **Evidence.** Fetch, then collect by command, not memory:
   - `scripts/board.sh` ([board](#board)): the issue's line gives its state, labels, card column and the PRs that close it, with CI and review (no line: read it from the `board.tsv` this run wrote);
   - `scripts/issue.sh N`: body and every comment (find the agent brief). On a re-route, pass the `updatedAt` you already read.
2. **State.** Derive the state from the evidence alone, using the [states table](#states). The card column is a claim to check, not evidence.
3. **Drift.** Card column ≠ the state's column → move the card (`scripts/move.sh N "<column>"`), then say from where to where. A closed issue with an open PR, or two open PRs closing it, is a conflict: report it and stop.
4. **Exit criterion.** Check the current state's way out, item by item, each with its evidence:
   - leaving `shaping`: every [definition of ready](#definition-of-ready) item, pass or fail;
   - leaving `verifying`: CI green, `flow/review` = `success` on the PR's current head, both read from `scripts/quick-merge.sh M`'s lines (`board.sh`'s CI rollup hides a missing `flow/review`), review findings resolved, no changes requested, PR body quotes the AC, PR not a draft;
   - in `awaiting-merge`: run `scripts/quick-merge.sh M` and print each checklist line, pass or fail, and its `mode:` line. `mode: automatic` with `verdict: quick merge`: merge it now, without asking, as [quick merge](#quick-merge) sets out, report it and route again;
   - other states: the "Leaves via" cell.
5. **Silent decisions.** In `shaping` or `ready`, list the brief's claims that are absent from the issue body and comments, change what a user or client sees, and that a maintainer could decide the other way: claim and alternative, four at most. In `shaping`, a draft brief's **Open questions** are among them. None → say "none"; no brief yet → say "no brief".
6. **Next.** Pick the recommended transition from the [choices](#choices) for this state. A [WIP limit](#wip-limits) over its cap wins: the recommendation drains that state first.
7. **Ask.** Print the [summary](#output), then call the question tool with the state's choices, recommended first and marked "(Recommended)", "Stop" last. When step 5 found silent decisions, add each as its own single-select question in the same call (a multi-select can't be pre-ticked): "<suggested answer> (Recommended)" first, the alternative second; four questions per call, the rest in a follow-up call. Run what they pick ([running a step](#running-a-step)), report what changed, then start again at step 1 with fresh evidence. An answer typed in "Other" is direction: follow it, then route again. Never end a turn with "run /flow #N" or any other line for the human to type when a choice could do it; the only typed lines are skills the Skill tool refuses and the `/clear` fallback of [clear session](#clear-session).

Done when the card matches the evidence and the human has either run the next action or chosen to stop.

## `/flow` with no issue

Run `scripts/board.sh` once and report from its lines alone, in board order per group. **Priority is board order**: the order the human drags cards into a column. "Top", "first" and "next" all mean the first line for that column; never rank by issue number or `updatedAt`.

1. **Your gates**: PRs in `awaiting-merge` (not a draft, CI green, `flow/review` success on the head, no changes requested; a ready PR whose CI is still running or whose head has no `flow/review` success is `verifying`, not a gate), each marked "quick merge" or "needs review" by `scripts/quick-merge.sh M` (run only for these PRs), and briefs awaiting approval. A PR whose `flow/review success on head` line fails is `verifying`, not a gate: list it under drift. With `mode: automatic`, a "quick merge" PR is no gate: merge it with `scripts/quick-merge.sh --merge --announce M` and list it under **Merged** with its merge commit.
2. **WIP**: count per capped state; flag any over.
3. **Drift**: cards whose column contradicts their issue or PR. Fix them as in step 3.
4. **Agent queue**: the top three `ready` cards.

End by asking as in step 7, with the recommended action first and the next two candidates as the other options. Priority: drift and WIP over cap, your gates, the queue's top card, then (queue empty) triage of the top `new` card. When that triage is the recommendation and [clear session](#clear-session) applies, "Clear session" takes the second slot and one other candidate follows.

## `/flow pickup`

Unattended: read [pickup](../pickup/SKILL.md) and follow it in full, not via the Skill tool.

## `/flow init`

Also `:init` (OMP's `/flow:init`). Read [init](../init/SKILL.md) and follow it in full, not via the Skill tool, then stop.

## `/flow stats`

Run `scripts/stats.sh [--since YYYY-MM-DD]`, show its report, then stop.

## Choices

At most four per question, including "Stop" (the tool adds "Other"). Recommended first; drop a choice whose precondition fails.

| State | Choices |
|---|---|
| `new` | Triage it (`flow:triage`) · Reject (`flow:triage`, rejected) · Stop. "Clear session" follows "Triage it" when [clear session](#clear-session) applies. |
| `shaping`, brief posted | Approve brief → `ready` · Revise brief ([shape](references/shaping.md) the open questions) · Block on a question → `blocked` · Stop |
| `shaping`, no brief | [Shape it](references/shaping.md), then write the brief · Block on a question · Stop |
| `blocked` | Answer arrived → `shaping` (swap `needs-info` for `needs-design`) and re-triage · Post a reminder to the person · Stop |
| `ready` | Implement in a fresh agent ([build](#running-a-step)) · Back to `shaping` · Stop |
| `building` | Resume in a fresh agent ([build](#running-a-step)) · Stop |
| `verifying` | Fix the failing exit item (review, CI, PR body; a draft the human pulled back: mark it ready once the rest passes) · Re-run review (starts the [verify agent](#verify-agent)) · Back to `building` · Stop. While a verify agent runs: say so and end the turn; route again when it reports. Never offers merge. |
| `awaiting-merge` | Merge PR #M, only when [quick merge](#quick-merge) passes in `suggest` mode (in automatic mode it's already merged by step 4) · Next issue: the top `ready` card ([build](#running-a-step)) or, queue empty, route the top `new` one from step 1, where its `new` choices offer [clear session](#clear-session) · Back to `verifying` (mark PR draft) · Stop. Never send the human to `/flow` for a merged issue. Any checklist item fails → no merge choice; the summary names the failing item. |
| `done`, `rejected` | Reopen → `new` · Stop |

A shape choice says how: "no grilling: N decisions, each with a default", or grilling and its fork. A spec-lane issue swaps Implement for `/to-spec` or `/implement-spec` (typed). A conflict from step 3 has one choice besides "Stop": the fix you propose.

## Clear session

Wherever a choice triages #K, add "Clear session" right after it when both hold: this session already routed, triaged or built an issue other than #K, and nothing it started is still running. Picked → read `references/clear-session.md`.

## Quick merge

`verdict: quick merge` from `scripts/quick-merge.sh M` → "Merge PR #M (Recommended)" is the first choice. Before any merge, picked or automatic, read `references/quick-merge.md`.

## Verify agent

Start it whenever a PR is opened or updated by a build or Resume, in pickup and on "Re-run review": first read `references/verify-agent.md`. One per PR; while it runs, don't push to its branch.

## Running a step

- **Skill**: invoke it with the Skill tool and the issue as argument. Name not found: [skill names](references/skill-names.md). When it finishes, don't end the turn: go back to step 1 and ask. When the tool refuses a skill as user-invoked, give the human the exact line to type (`/to-spec #33`) and stop until their next `/flow`.
- **Build**: runs in a fresh agent, so triage and shaping chat stays out of it. Read `references/build.md` and start the agent as it says.
- **Routine command** (see [authorization](#authorization)): run it.
- **Gate**: the human's act. Before asking, show what to check (the brief and its AC; the PR, its CI and review). Picking "Approve brief", or "approved" in their words, passes the brief gate: move the card to `ready` and remove whichever of `needs-design` and `needs-info` it carries. Silent decisions where they picked the alternative are rewritten into the brief, and the issue stays in `shaping`.
- **Blocked**: show the question for the person it waits on, and stop.

One transition per answer. Each run ends by reporting what changed (card, PR, commit).

## Output

```
#23 · verifying · card To Review (ok)
Exit: CI green ✓ · review clean ✓ · AC quoted in PR body ✗
Silent decisions: none
Next: add the AC to PR #37's body
```

Then the question: `Fix PR body (Recommended)` · `Re-run review` · `Back to building` · `Stop`.

Keep that shape; detail only failed checks. Outside a confirmed run, change nothing but card positions.

# The flow

Rule zero: **a stage reads the previous stage's artifact, never the chat.** Every stage can start fresh from the repo and the tracker. One issue per unit of work; its state is the single source of truth.

## States

| State | True when | Leaves via | Column |
|---|---|---|---|
| `new` | issue exists, untriaged | triage picks lane, or rejects | To Refine |
| `shaping` | open questions remain | AC written and approved | To Refine + `needs-design` |
| `blocked` | waiting on a person's answer; the label wins over a branch or PR | answer arrives → `shaping` (revise the brief, then Resume on the existing branch) | To Refine + `needs-info` |
| `ready` | agent brief approved | an agent picks it up | Todo |
| `building` | branch, no PR yet | PR opened, ready for review | In Progress |
| `verifying` | open PR whose CI isn't green yet, whose current head has no `flow/review` = `success`, has changes requested, or was turned back into a draft; agent fixing | CI green, `flow/review` = `success` on the current head, AC in PR body | To Review |
| `awaiting-merge` | open PR, not a draft, CI green, `flow/review` = `success` on the current head, no changes requested | **human** merges (or flow, on a [standing yes](#gates)) | To Review |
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
- **Spec**: a feature needing several PRs. The spec is the parent issue; tickets are sub-issues with blocking edges (`/to-spec`, then `/to-tickets`, both user-invoked), each moving through the states on its own. The parent is `done` with its last child.

## Gates

Two, both human: **approve the brief** (`shaping → ready`) and **merge** (`awaiting-merge → done`). For a [quick merge](#quick-merge) the agent runs the merge, but only after the human picks "Merge PR #M": that pick, not the agent, passes the gate. A repo whose AGENTS.md or CLAUDE.md holds `flow quick merge: automatic` has given a standing yes for PRs that pass quick merge, and flow merges those without asking; running pickup gives one for small-lane PRs. A PR that needs review waits. Everything else is automated: the repo's checks, CI, review. Add a checkpoint only after an automated one let something bad through.

## WIP limits

`awaiting-merge` ≤ 3 (full → no new PRs). `shaping` ≤ 2.

## Rules

- **AC are the thread**: triage writes them, build tests them, review checks them, the PR body quotes them.
- **Done means pushed**: build ends with an open PR, not staged work.
- **Git and PR work goes through `andboson:pr`.** Branch, commit, PR, its body, marking it ready: load it once per agent, at the first such step, and reuse its rules (Skill tool; reload if compacted). Plain `git`/`gh` only if it's refused, and say so.
- **One PR per issue, based on the default branch.** Stack only on a real dependency, say so in the PR body, retarget before the base merges.
- **The stage that finishes moves the card.**
- **Learn weekly.** `flow:retro` (user-invoked) turns repeated review findings and blockers into issues proposing lint rules, tests or CLAUDE.md lines.

## Authorization

Installing this plugin authorizes the flow's routine steps; run them without asking: move cards; push the issue's feature branch; mark an issue blocked (a `Blocked:` comment and `needs-info`); post pickup's draft brief with `needs-design`; open a PR **ready for review** (never a draft) with `Closes #N`; start the [verify agent](#verify-agent), let it push its fixes and set the `flow/review` status; push review fixes; mark a draft PR ready once the `verifying` exit passes.

Ask first: merging (the "Merge PR #M" choice is that ask; automatic mode or pickup's [yes](#gates) skips it), pushing to the default branch, force-pushing, closing issues by hand, anything outside the issue's branch. A repo's `CLAUDE.md` that says otherwise wins.

## Board

A GitHub Project (v2) the repo's issues are on, with a single-select `Status` field holding the columns above. Run from the repo, the scripts next to this file read and move it; they need `gh`'s `project` scope.

- **`scripts/board.sh`**: a line per issue, in board order (priority): number, state, column, labels, PRs (`#PR:draft|ready|merged|closed:<ci>:<review>`), issue `updatedAt`, card `updatedAt` (if open), title; last line counts clean issues closed 7+ days ago.

Other scripts, columns, cache, setup: read `references/board.md` when a script errors, columns differ, or setup or a retro needs it.
