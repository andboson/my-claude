# flow

`/flow:flow`, from the `flow` plugin, takes a GitHub issue from idea to merged pull request. It works out where the issue really stands, fixes its board card if the card is wrong, and offers you the next steps as choices. It runs the one you pick, then asks again, until you stop.

> **GitHub only, for now.** Issues, pull requests and CI come from GitHub through `gh`, and the board is a GitHub Project (v2). Other trackers and boards aren't supported yet.

The flow is defined in [`SKILL.md`](SKILL.md), once, for every repo. Repos carry no flow files.

## Usage

| Command | What it does |
| --- | --- |
| `/flow:flow #24` | Routes issue #24: reads its state, fixes the card, checks the exit criterion, asks what to do next |
| `/flow:flow` | What waits on you: PRs to review, briefs to approve, WIP over its limit, cards in the wrong column, the agent queue |
| `/flow:init` | Sets the repo up. First asks what to set up: everything, the board, the docs, or the reviewer and merge mode. Then checks steering files, architecture doc, glossary, the board, its columns and labels, offers to fix each gap, and asks about [automatic merge](#gates) and an [external review command](#external-review-command) |
| `/flow:flow init` | Runs `/flow:init` through the router. OMP has no `plugin:skill` commands, so there type `/skill:flow init` (not `/flow:init`, which OMP sends as plain text, nor `/skill:init`, which other plugins' `init` can shadow) |
| `/flow:flow stats [--since YYYY-MM-DD]` | Time per state, `Blocked:` comments and completed issues per week, last 4 weeks by default. Changes nothing ([ADR 0007](../../../../docs/adr/0007-flow-stats-data-sources.md)) |
| `/flow:pickup` | Unattended: builds the top `ready` card in a fresh agent, in its own git worktree, and starts the verify agent on its PR. With nothing to build, it drafts a brief for the top `new` card instead. Never asks; skips the run while its last build or verify agent is still going, or 3 PRs already wait for your merge. A build that died is marked `blocked` so you see it. `/flow:flow pickup` still works |

You answer with clicks. Each question puts the recommended choice first, and Stop last. Anything you type in "Other" is taken as direction.

After a session has worked on one issue, with none of its agents still running, the next triage choice comes with a "Clear session" choice after it: pick it and the agent clears the session, so the next `/flow` starts fresh. Where the app can't (plain CLI, a pinned or Remote Control session), type `/clear`.

To pick up `ready` cards on a schedule, run pickup from `/loop`, one loop per clone. It builds in a worktree under `.claude/worktrees/`, so you can keep working in your checkout:

```
/loop 1h /flow:pickup
```

`/loop 1h /flow:flow pickup` still works.

A worktree is removed once its build and review are over, and each run sweeps leftovers. One that holds uncommitted work (or a commit on no branch) on an unfinished issue is kept; the report or the `Blocked:` comment names it. Remove it with `git worktree remove` before working on that branch yourself. See [ADR 0004](../../../../docs/adr/0004-flow-pickup-worktree.md).

`/loop` runs only while that session stays open, and the verify agents it starts end with it. A cloud routine (`/schedule`) keeps going without you, but its environment needs `gh` with the `project` scope.

Pickup only builds briefs you approved, so both gates stay yours. With none to build, it triages the top `new` card and drafts a brief with its open questions, while `shaping` is under its limit of 2: the card waits in `shaping` for your approval. It closes and rejects nothing ([ADR 0009](../../../../docs/adr/0009-flow-pickup-drafts-briefs.md)). A blocker ends as `blocked` on the issue, with a `Blocked:` comment for you to answer.

### Stopping pickup

- **A `/loop`:** each run's report ends with a "Stop pickup" button, or, where there's no button, a line saying to type `stop pickup`. Either deletes the loop's job. A verify agent still running finishes on its own.
- **A run in progress:** press Esc.
- **A cloud task:** pause or delete it with `/schedule`.

## States

```mermaid
stateDiagram-v2
    direction LR
    [*] --> new: issue opened
    new --> shaping: triage
    shaping --> ready: you approve the brief
    ready --> building: implement
    building --> verifying: PR opened
    verifying --> awaiting_merge: flow/review success, CI green
    awaiting_merge --> done: you merge
    done --> [*]
```

The happy path. Off it: an issue triage can settle at once skips `shaping`, `blocked` waits on someone's answer, `rejected` is won't-do, and most states can step back one. `awaiting_merge` is `awaiting-merge` in the skill, because Mermaid doesn't allow hyphens in state names.

Every state maps to a board column. Where states share a column, a label tells them apart:

| State | Column | Label or PR |
| --- | --- | --- |
| `new` | To Refine | — |
| `shaping` | To Refine | `needs-design` |
| `blocked` | To Refine | `needs-info` |
| `ready` | Todo | — |
| `building` | In Progress | — |
| `verifying` | To Review | PR open, CI not green yet, no `flow/review` success on the head, changes requested, or a draft |
| `awaiting-merge` | To Review | PR open, not a draft, CI green, `flow/review` success on the head |
| `done` | Done | — |
| `rejected` | Done | `wontfix`, closed as not planned |

The state comes from evidence: the issue, its labels, its PRs, CI and review. The card's column is only a claim. When they disagree, the flow moves the card and tells you from where to where.

## Stages

| Stage | Runs | Leaves behind |
| --- | --- | --- |
| Triage | `flow:triage` | category, lane, and an agent brief or triage notes |
| Shape | questions with a suggested answer first, or `grilling` + `domain-modeling` for a real fork | settled decisions, glossary and ADR updates, the brief |
| Build | `flow:implement`, in a fresh agent so shaping chat stays out | tests for each acceptance criterion, commits, a PR ready for review |
| Verify | the verify agent: an independent `andboson:go-review` or `code-review`, plus your [external command](#external-review-command) when set, then the [security scan](#security-scan) and the CI loop | review passed (nothing fixable left), `flow/review` success on the head, CI green |
| Ship | you merge | — |
| Learn | `/flow:retro [days]`, by hand, weekly | issues proposing a lint rule, test or `CLAUDE.md` line for each finding or blocker that came up twice |

Every PR `flow:implement` opens carries a `Review findings` section: run standalone, what its review found and what was done, or `None.`; started by `/flow`, an empty one the verify agent fills. `/flow:retro` reads those sections, `Blocked:` comments and human review comments, groups what recurred, and asks you to accept, edit or drop a proposed fix for each. Each accepted one becomes an issue in To Refine; the retro changes nothing else.

The **agent brief**, a comment on the issue, is the contract: current and desired behavior, acceptance criteria, out of scope. Each stage reads the previous stage's output from GitHub, never from the chat, so any stage can start in a fresh session.

After a PR opens, a background **verify agent** reviews it independently: it reads only the agent brief and the diff, never the build's chat. It adds its findings to the PR's `Review findings` section, posts the round as a GitHub review (the verify brief sets out its format), then sets the commit status `flow/review` on the head: `success` when no acceptance criterion is unmet and no fixable finding is left ([ADR 0012](../../../../docs/adr/0012-flow-fixes-every-fixable-finding.md)), `failure` otherwise. It pushes nothing for review findings, so the agent that approves a head never wrote it: a fixer pushes, then a fresh verify agent reviews. Then it waits for the checks and fixes a failing one (up to 3 CI fixes, counted by `ci ·` bullets in the section); a CI fix needs a fresh review. A denied call is reported with its exact text and your next step, never retried. A PR reaches `awaiting-merge` only with `flow/review` success on its current head, so any later unreviewed push sends it back to `verifying`. It never edits `.github/`, weakens tests, force-pushes, turns the PR into a draft or merges. See [ADR 0001](../../../../docs/adr/0001-flow-verify-agent.md) and [ADR 0011](../../../../docs/adr/0011-flow-verify-agent-self-healing.md).

### Security scan

When a PR changes a dependency manifest, lockfile or Dockerfile, the verify agent also scans those files with [`trivy`](https://trivy.dev), if it is installed, and reports only what the PR adds. A new High or Critical finding is fixed, or holds `flow/review` at `failure`. To accept one, merge the PR yourself in GitHub: no comment or label does it, since agents post with your account. Lower ones are listed in the PR body. Without `trivy` the PR says `security scan skipped: trivy not installed`; a scan that fails is a `failure`. See [ADR 0008](../../../../docs/adr/0008-flow-security-scan.md).

### External review command

To get a second opinion from another model or agent, name it in the repo's `.flow.yml`:

```yaml
review_command: claude --model sonnet   # or: omp --model <provider>/<model>
review_timeout: 30                      # minutes, default 10
```

The older line `flow review command: <command>` in AGENTS.md (`/flow:init` writes it) still works. A plain `omp` or `claude` command gets the flags that make it answer once, with no tools, skills or saved session. Any other CLI runs as written and must read a prompt on stdin and print findings on stdout.

It adds to the built-in review, which still runs. The external reviewer sees only the agent brief and the diff, so the verify agent checks each of its findings against the code before it counts, and lists the dismissed ones in its review. Both settings count only once on the PR's base branch, and a command that fails sets `flow/review` to `failure`. The verify agent runs it on your machine, in an empty temporary directory, so a relative path like `./scripts/review` fails: name a command on `PATH`. It still runs with your permissions and `HOME`, so treat a change to it like a change to a script. See [ADR 0013](../../../../docs/adr/0013-flow-external-review-adds-to-built-in.md).

## Gates

Two steps are always yours: **approving the brief** (`shaping` → `ready`) and **merging**. The flow merges only when you pick "Merge PR #M". It offers that choice, first, for a PR with green CI, `flow/review` success on its head, no changes requested and a small blast radius (judged by what it touches, not its size) that a single revert undoes: no CI config, dependency, Dockerfile or migration change, not breaking, and no release on merge. `scripts/quick-merge.sh` runs the checks and prints each one; any failure leaves merging to you in GitHub.

To skip that pick, put the line `flow quick merge: automatic` in the repo's AGENTS.md or CLAUDE.md (`/flow:init` offers to). It is your standing yes for PRs that pass quick merge: `/flow` and `/flow:pickup` then merge them without asking and comment on each PR with the commit and the command that reverts it. A PR that fails any check still waits for you. Without the line, `/flow:pickup` still merges a quick-merge PR whose brief chose the small lane, the same way: running pickup is your yes for those ([ADR 0005](../../../../docs/adr/0005-flow-pickup-merges-small-lane.md)). See [ADR 0002](../../../../docs/adr/0002-flow-automatic-quick-merge.md).

Installing the plugin authorizes the routine steps, which run without asking:
- moving cards;
- posting pickup's draft brief and adding `needs-design`;
- pushing the issue's branch;
- opening a PR ready for review (never a draft) with `Closes #N`;
- the fixer's pushes and the verify agent's `flow/review` status;
- marking a draft PR ready again once review is clean and CI is green.

Branch, commit and PR work goes through `andboson:pr`. Merging (outside automatic quick merge), pushing to the default branch and force-pushing always ask first. A repo's `CLAUDE.md` can override any of this.

WIP limits: at most 3 PRs waiting for your merge, and at most 2 issues in `shaping`.

## Priority

Priority is the order of cards within each column, as you drag them on the board. "Next" always means the top card of the column.

## Board scripts

[`scripts/`](scripts) keeps GitHub calls few and small:

| Script | Does |
| --- | --- |
| `board.sh` | Whole board in one GraphQL call, in card order: state, column, labels, PRs with CI and review |
| `issue.sh N [SINCE]` | Issue body and comments, cached until the issue's `updatedAt` changes |
| `move.sh N "Column"` | Moves a card in one call |
| `init.sh [projects\|link N\|create\|options\|labels]` | `/flow:init`'s audit, read-only; with an argument, fixes one board gap |
| `review.sh N M` | The verify agent's external review: runs the repo's review command on the brief and the diff, prints its findings; `review: built-in` when none is set |
| `security-scan.sh M` | The verify agent's security scan: runs `trivy` on the PR's and the base branch's dependency files and Dockerfiles, prints what the PR adds |
| `worktree.sh add N [branch]\|remove N\|sweep [N...]` | Pickup's worktrees: creates one, removes it, sweeps finished ones |
| `stats.sh [--since YYYY-MM-DD]` | `/flow stats`'s report: time per state, `Blocked:` comments and completed issues per week, read-only |
| `retro.sh [DAYS]` | The retro's evidence: merged PRs' review findings, `Blocked:` comments and human review comments, last 7 days by default |

The cache lives in the clone's git directory (`.git/andboson-flow/`). Git never commits it, and worktrees share it. The board, CI and review are always fetched live.

## Setup

1. Install Matt Pocock's `mattpocock-skills`, for `tdd`, `grilling` and `domain-modeling`, from any marketplace that carries it. For example: `claude plugin marketplace add mattpocock/skills`, then `claude plugin install mattpocock-skills@mattpocock`.
2. Install the plugin: `claude plugin install flow --marketplace andboson/my-claude`. It brings `andboson` with it, for `pr` and `go-review`.
3. Have `gh` signed in with the `project` scope: `gh auth refresh -s project`.
4. Run `/flow:init` in the repo. It checks for agent steering files, an architecture doc and a glossary, and that the repo has a GitHub Project (v2) with a `Status` field holding To Refine, Todo, In Progress, To Review, Done and the labels `needs-design`, `needs-info` and `wontfix`. It offers to fix each gap (draft the doc, link or create the Project, add the columns and labels) and writes only what you accept. If your columns are named differently, the flow asks once how they map.
5. In the project's Workflows settings, which `/flow:init` can't reach: *Item added* → To Refine, *Auto-add* for the repo's issues, *Pull request linked to issue* → To Review, *Item closed* → Done, for issues closed outside the flow and by a merge queue (a flow merge moves its own card).
