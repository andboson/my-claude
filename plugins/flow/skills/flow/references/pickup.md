# `/flow pickup`

Paths like `scripts/…` are relative to the flow skill directory, one level up from this file.

Unattended: built to run on a schedule (`/loop 1h /flow:flow pickup`), so it never asks anything. It builds at most one `ready` card per run. Every card it can take has a brief the human already approved, so no gate is skipped.

1. **Merge.** Run `scripts/board.sh`, then `scripts/quick-merge.sh M` for each PR in `awaiting-merge`. Each whose output reads `mode: automatic` and `verdict: quick merge`: merge it with `scripts/quick-merge.sh --merge --announce M` ([quick merge](quick-merge.md)). In `suggest` mode, merge nothing.
2. **Guards.** Skip the run, changing nothing, when any of these holds, and say which:
   - a build agent or [verify agent](verify-agent.md) this session started is still running (they share this checkout);
   - `awaiting-merge` is at its [WIP limit](../SKILL.md#wip-limits), counting only PRs not merged in step 1 whose `scripts/quick-merge.sh M` passes `flow/review success on head`.
3. **Stalls.** Nothing of this session is running, yet an issue is `building` with its card unchanged for 2 hours, or the working tree has uncommitted changes: the build that left them died. Mark that issue blocked (the one whose branch is checked out, for a dirty tree), as the implement skill's "Blocked" section sets out, with a `Blocked:` comment saying the build stalled and listing any uncommitted files, which you leave as they are. Then skip the run. A dirty tree on no issue's branch: skip and say so. An issue `building` for less than 2 hours: skip; it may be building elsewhere.
4. **Pick** the top `ready` card, in board order, whose brief (`scripts/issue.sh N`) chose the small lane; pass over spec-lane cards, which need typed commands. None → skip. Fix its drift as in step 3 of `/flow #N`.
5. **Build** it as in [running a step](../SKILL.md#running-a-step): a fresh agent, then the [verify agent](verify-agent.md) on its PR. A blocker becomes `blocked` on the issue and waits there for the human. Don't route again afterwards: go to Report.
6. **Report** in a few lines: each PR merged in step 1 with its merge commit, the card taken (or why none), the PR or the blocker, and the verify agent's state. Then end the run.

Pickup never triages, shapes or approves a brief: the human's `/flow` does those. It merges only in step 1, only in automatic mode, and only a PR whose verdict is `quick merge`; in `suggest` mode its report may say a ready PR qualifies for quick merge.
