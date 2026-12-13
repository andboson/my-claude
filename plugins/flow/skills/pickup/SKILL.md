---
name: pickup
description: Builds the top small-lane `ready` card unattended, in a fresh agent, and starts the verify agent on its PR. With nothing to build, drafts a brief for the top `new` card. Never asks. Meant for a schedule, such as `/loop 1h /flow:pickup`. Also runs as `/flow:flow pickup`.
disable-model-invocation: true
---

# Pickup

Paths like `../flow/scripts/…` are relative to this skill's directory. [The flow](../flow/SKILL.md#the-flow) defines the states, the board and what runs [without asking](../flow/SKILL.md#authorization).

Unattended: built to run on a schedule (`/loop 1h /flow:pickup`), so it never asks anything. It builds at most one `ready` card per run, in a git worktree of its own, so the checkout's state and branch never matter. Every card it can build has a brief the human already approved, and a brief it drafts waits for that approval, so no gate is skipped.

1. **Merge.** Run `../flow/scripts/board.sh`, then `../flow/scripts/quick-merge.sh M` for each PR in `awaiting-merge`. Each whose output reads `verdict: quick merge` ([quick merge](../flow/references/quick-merge.md)): when the brief of every issue it closes (`../flow/scripts/issue.sh N`) chose the small lane, merge it with `../flow/scripts/quick-merge.sh --merge --pickup M`, in either mode; otherwise only with `mode: automatic`, with `../flow/scripts/quick-merge.sh --merge --announce M`.
2. **Guards and sweep.** A build agent or [verify agent](../flow/references/verify-agent.md) this session started is still running (one at a time): skip the run, changing nothing. Otherwise run `../flow/scripts/worktree.sh sweep N…`, listing the issues that are `done`, step 1's merges included: it removes every pickup worktree that holds no work, and a done issue's even with leftover files. Then skip the run when `awaiting-merge` is at its [WIP limit](../flow/SKILL.md#wip-limits), counting only PRs not merged in step 1 whose `../flow/scripts/quick-merge.sh M` passes `flow/review success on head`. Say why you skip.
3. **Stalls.** An issue `building` with its card changed in the last 2 hours: skip; it may be building elsewhere. Otherwise a build or verify agent died on each issue still `building`, and on each `verifying` one with a `dirty N` line whose PR head has no finished `flow/review` status (missing or `pending`): mark it blocked, as the implement skill's ["Blocked"](../implement/SKILL.md#blocked) section sets out, with a `Blocked:` comment saying the build stalled and giving the worktree's path and uncommitted files if it has one, which you leave as they are. Marked any → skip the run. Any other dirty worktree stays and stops nothing. A `verifying` PR with no agent running, whose `flow/review` is `failure` with findings: run the fixer loop of the [verify agent](../flow/references/verify-agent.md) for it, within its limit, instead of picking a new card; one whose head has a CI fix and no status: start a fresh verify agent on it.
4. **Pick** the top `ready` card, in board order, whose brief (`../flow/scripts/issue.sh N`) chose the small lane, and fix its drift as in step 3 of [`/flow #N`](../flow/SKILL.md#flow-n); pass over spec-lane cards, which need typed commands. None → draft instead of building, then go to Report:
   - with `shaping` at its [WIP limit](../flow/SKILL.md#wip-limits), say so and skip;
   - otherwise take the top `new` card in board order (none → skip) and draft it in a fresh agent (`general-purpose`, foreground), so its text never enters this session, which can merge. Don't read the issue yourself. Give the agent the working directory, the issue number and the absolute paths of [triage](../triage/SKILL.md) and its [unattended draft](../triage/UNATTENDED.md), and tell it to follow the latter and report only `brief`, `reject` or `not enough detail`. At most one draft per run.
5. **Build** it in a worktree. `../flow/scripts/worktree.sh add N [branch]` prints its path; pass the branch when the issue already has one. It fails (such as the checkout holding that branch) → say so and pick the next card as in step 4. Then build as in [build](../flow/references/build.md): a fresh agent, then the [verify agent](../flow/SKILL.md#verify-agent) on its PR, with that path as the working directory and this added to both agents' tasks:
   > Work only in `<worktree>`: run git as `git -C <worktree>`, start any other shell command that depends on the working directory with `cd <worktree> &&`, give file tools paths inside it, and never touch another checkout. Give review skills the PR number.

   When no verify agent follows the build, and again when the verify agent reports (usually after this run has ended), run `../flow/scripts/worktree.sh remove N`. It refuses a worktree that holds work: keep it and name it. A blocker becomes `blocked` on the issue and waits there for the human. Don't route again afterwards: go to Report.
6. **Report** in a few lines, ending on a PR's `Result:` line as in the [flow output](../flow/SKILL.md#output): each PR merged in step 1 with its merge commit, the worktrees swept or kept, the card taken (or why none), the card drafted and its recommendation, the PR or the blocker, and the verify agent's state. End with the [Stop choice](#stop-choice). Then end the run.

Pickup drafts briefs but never approves a brief, rejects or closes an issue, or moves a card to Todo: the human's `/flow` does those. It merges only in step 1 and only a PR whose verdict is `quick merge`: from a small-lane brief in either mode, since running pickup is the human's standing yes for those ([ADR 0005](../../../../docs/adr/0005-flow-pickup-merges-small-lane.md)), any other only in automatic mode. Its report may say a PR left waiting qualifies for quick merge.

## Stop choice

Every report, a skipped run's too, ends by offering to stop the loop that runs pickup. Never with a question that blocks: the loop must not wait on it.

- Where the harness has a next-step box that doesn't block (Claude Code desktop): a "Stop pickup" button.
- Elsewhere: one line, "Say `stop pickup` to stop this loop."

Picked or said: list the session's recurring jobs, delete the one whose prompt runs pickup (the `/loop` cron job), and report that the loop stopped. No such job (a one-off run, a cloud task): stop nothing and say so; a cloud task stops with `/schedule`. Leave a verify agent that is still running alone; say it will finish on its own.
