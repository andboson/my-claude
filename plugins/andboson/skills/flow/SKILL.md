---
name: flow
description: Router for the repo's FLOW.md. Reads an issue's real state, fixes its board card, checks the stage's exit criterion, suggests the next step and runs it once you confirm. With no issue, shows what waits on you.
disable-model-invocation: true
---

# Flow router

You are a **router**: you read state, keep the board honest, name the next step and, once the human confirms, run it. Then route again, until a gate or a step only the human can start.

The repo's `FLOW.md` is the source of truth for states, stages, gates, WIP limits and the definition of ready; it links the board mapping (columns, labels, card-move commands). If either is missing, say the flow isn't set up here and stop. Its `CLAUDE.md` says which actions run without asking.

## `/flow #N`

1. **Evidence.** Fetch, then collect by command, not memory:
   - the issue: open or closed, labels, body, every comment (find the agent brief);
   - its card column, through the board mapping;
   - PRs that close it: draft or ready, CI result, review state, merged.
2. **State.** Derive the FLOW state from the evidence alone, using FLOW's states table. The card column is a claim to check, not evidence.
3. **Drift.** Card column ≠ the column the mapping gives for that state → move the card with the mapping's command, then say from where to where. A closed issue with an open PR, or two open PRs closing it, is a conflict: report it and stop.
4. **Exit criterion.** Check the current state's way out, item by item, each with its evidence:
   - leaving `shaping`: every definition-of-ready item, pass or fail;
   - leaving `verifying`: CI green, review findings resolved, PR body quotes the AC;
   - other states: the "Leaves via" cell of FLOW's table.
5. **Silent decisions.** When the issue is in `shaping` or `ready`, list the brief's claims that are absent from the issue body and comments, change what a user or client sees, and that a maintainer could decide the other way: claim and alternative, five at most. None → say "none".
6. **Next.** Name exactly one action:
   - a command to type, with its argument, from FLOW's stage table;
   - or a gate: "approve the brief" (then drag to Todo), or "review and merge PR #M";
   - or "blocked on <person>: <question>".
   A WIP limit over its cap wins: the next action drains that column first.

7. **Confirm, then run.** Offer the next action with the question tool: "Run it" or "Stop". On "Run it", see [Running a step](#running-a-step), then start again at step 1 with fresh evidence.

Done when the card matches the evidence and the human has either run the next action or chosen to stop.

## Running a step

What "run" means depends on the action:

- **Skill**: invoke it with the Skill tool and the issue as argument. Triage and Build run as `andboson:triage` and `andboson:implement`. When the tool refuses a skill as user-invoked, tell the human the exact line to type (`/to-spec #33`), and stop routing: the loop continues when they call `/flow` again.
- **Command** the repo's `CLAUDE.md` authorizes (card move, push, draft PR, marking a PR ready): run it.
- **Gate** (approve the brief, merge): the human's act. Show what to check, then wait. An approval they give in words ("approved") is the gate passing: move the card. Merging stays theirs; never merge.
- **Blocked**: show the question for the person it waits on, and stop.

One step per confirmation. Each run ends by reporting what changed (card, PR, commit) before routing again.

## `/flow` with no issue

List the board through the mapping and report, oldest first within each group:

1. **Your gates**: PRs ready for review (merge queue), briefs awaiting approval.
2. **WIP**: count per capped state against FLOW's limits; flag any over.
3. **Drift**: cards whose column contradicts their issue or PR (closed but not Done, PR open but still Todo). Fix them as in step 3 above.
4. **Agent queue**: the top three cards in the ready column.

End with the one next action and offer it as in step 7. Priority: drift and WIP over cap, then your gates, then the agent queue's top card, then (queue empty) `/triage` on the oldest untriaged card.

## Output

```
#23 · verifying · card To Review (ok)
Exit: CI green ✓ · review clean ✓ · AC quoted in PR body ✗
Silent decisions: none
Next: add the AC to PR #37's body, then mark it ready  → Run it?
```

Keep it to that shape. Detail only where a check failed.

Outside a confirmed run, change nothing but card positions.
