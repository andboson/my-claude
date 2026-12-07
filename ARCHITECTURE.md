# Architecture

`my-claude` is a Claude Code plugin marketplace. Claude Code (or OMP, which reads Claude plugins) installs plugins from it, and each plugin's skills, hooks and scripts run inside the user's session. Nothing here runs as a service.

## Components

| Component | Owns | Talks to |
|---|---|---|
| Marketplace (`.claude-plugin/marketplace.json`) | the list of plugins and where each one lives | Claude Code's plugin installer |
| `andboson` plugin | Go rules (`go-conventions`), Go review in a forked subagent (`go-review`), comment cleanup, and the git and PR conventions (`pr`) | `git`, `gh`, the Go toolchain |
| `flow` plugin | the issue-to-merge process: states, gates, WIP limits and the board | GitHub issues, PRs, commit statuses and Projects (v2) through `gh`; `andboson:pr` and `go-review`; `mattpocock-skills` (`tdd`, `grilling`, `domain-modeling`) |
| `session-mod` (in `mods/`) | a docked pane with session stats, the branch's PR and system load | Claude Code's mod/hooks API, `gh`, `/proc` |

## flow

`flow` is a **router** plus **stage skills**.
- **Router** (`plugins/flow/skills/flow/SKILL.md`): reads an issue's real state, fixes its card on the board, checks the exit criterion of the stage it is in, and offers the next transitions as choices.
- **Stage skills:**
  - `triage` writes the agent brief;
  - `implement` builds from the brief in a fresh agent and opens a PR;
  - a background **verify agent** reviews and fixes the PR, sets the `flow/review` commit status, and drives CI to green;
  - `retro` turns repeated review findings into issues;
  - `init` sets a repo up.

Rule zero: **a stage reads the previous stage's artifact, never the chat.** The artifacts live on GitHub:
- the issue and its **Agent Brief** comment, which is the contract;
- the board card, which is a claim the router checks;
- the PR, with `Closes #N`, the acceptance criteria and a `## Review findings` section;
- the `flow/review` status on the PR's head.

So any stage can start in a fresh session.

```
new ──triage──▶ shaping ──brief approved (human)──▶ ready ──implement──▶ building
  ──PR opened──▶ verifying ──review + CI green──▶ awaiting-merge ──merge (human)──▶ done
```

The two gates (approve brief, merge) are human. Everything else is automated.

### Scripts and data

The skills call `plugins/flow/skills/flow/scripts/*.sh` and never query GitHub ad hoc. All shared state comes through `lib.sh`.

| Script | Does |
|---|---|
| `board.sh` | reads the whole Project in one paginated GraphQL call, one line per issue in board order (the human's priority), and caches it |
| `issue.sh N [SINCE]` | prints an issue's body and comments, cached by the issue's `updatedAt` |
| `move.sh N COLUMN` | sets the card's `Status`, adding a missing card to the Project first |
| `quick-merge.sh [--merge] M` | prints the quick-merge checklists (awaiting merge, blast radius, two-way door), and merges the PR's current head on request |
| `retro.sh [DAYS]` | collects merged PRs' review findings, `Blocked:` comments and human review comments |
| `init.sh` | audits steering docs and the board setup, and fixes each gap on request |

The cache lives in `andboson-flow/` inside the clone's git common dir (never committed, shared by its worktrees). It holds:
- the project id;
- the `Status` option ids;
- the last board;
- issue text keyed by `updatedAt`.

CI and review state are always read live.

Decisions with trade-offs are recorded in `docs/adr/`.
