# 0010. Flow settings live in `.flow.yml`; a local board replaces GitHub entirely

Status: proposed (issue #53)

## Context

Flow keeps its settings as prose lines in AGENTS.md or CLAUDE.md (`flow review command: …`, `flow quick merge: automatic`, [ADR 0002](0002-flow-automatic-quick-merge.md), [ADR 0003](0003-flow-external-review-command.md)). Those files are edited by everyone, including agents; init had to create a stub AGENTS.md to hold two lines; and an agent once pushed that edit straight to the default branch. The project id is cached per clone, so a second clone asks "which project?".

Issue #53 asks for a board that works offline. GitHub is the only backend: issues, comments (agent briefs), the Project's Status column, labels, PRs and CI.

## Decision

### Settings: `.flow.yml`

One flat `key: value` file at the repo root, read from the PR's base branch (the local default branch when offline). Flat, so `sed` still parses it and it stays valid YAML: no flow script uses `yq`.

```yaml
board: github            # or: local
project: 4               # github only; replaces the per-clone "which project?" cache
prs: github              # or: local; only with board: local (default: local)
quick_merge: automatic   # default: suggest
review_command: claude -p --model sonnet
```

Base branch only, as before: a PR can't change the command that reviews it. Init writes the file through a PR and moves any old AGENTS.md or CLAUDE.md lines into it. For one release the scripts read `.flow.yml` first, then the old lines.

### Local board

`board: local` moves tickets and the board off GitHub. Where the work is reviewed and merged is a second, independent choice, `prs`, which init asks right after the board question:

| `board` | `prs` | Tickets and board | Review and merge |
| --- | --- | --- | --- |
| `github` | `github` | GitHub issues and Project | GitHub PRs and CI (today) |
| `local` | `github` | local | GitHub PRs and CI: for people who don't want the GitHub board but still want PRs |
| `local` | `local` | local | local branch and merge: fully offline |

`board: github` with `prs: local` is not offered: a GitHub issue's `Closes #N` only works from a GitHub PR.

With `prs: github` a local ticket links its PR by URL and flow reads CI and review from that PR; merging is the human's, on GitHub, as today. The PR body carries `Refs L-12`, never `Closes`: see ticket ids below.

With `prs: local` (offline, no GitHub at all) the local board holds what GitHub held:

- **Tickets**: body, comments (so the agent brief), labels and status, one file per ticket.
- **Transitions**: an append-only log, one timestamped line per status change. `stats.sh` and `retro` read history, not just the current column.
- **PRs and CI** (only `prs: local`): a ticket's work is a local branch. Verify records its review and test result on the ticket. Merge is a local `--no-ff` merge of that branch, never a commit on the default branch. The human still decides.

Tickets are numbered `L-12`, never `#12`. A `Closes #12` in a commit or PR body would resolve against a real GitHub issue; flow closes the local ticket itself on merge, seen locally or as a merged PR.

### Where the state lives

In the clone's git common dir, in a folder **beside** `andboson-flow/`, not inside it: that folder is a cache, deleted on an id error. Not in the working tree: every card move would be a commit on the default branch, or ride a feature branch from a worktree.

Writers (pickup, the build worktree, the verify agent, a human session) may run at once: write a temp file, then `mv` it into place; the log is appended with one `>>` per line.

### The page

The plugin ships one HTML template. A script renders a copy with the data inlined, beside the state: a page opened from `file://` usually can't fetch a sibling JSON file. Read-only at first; changes go through scripts like `move.sh`. Serving it on session start is out of scope.

## Consequences

- State is per clone. A second clone, or a cloud pickup run, sees an empty board. `board.sh` says "board: local, no state in this clone" instead of printing nothing. `ponytail:` upgrade path: keep the same files on an orphan branch (`flow/board`), which worktrees already share and a push shares with other machines.
- `.flow.yml` can be guarded with CODEOWNERS, which AGENTS.md can't be without guarding unrelated prose.
- `board: local` skips the GitHub Project's Workflows steps in init; with `prs: local` it also drops `gh` as a dependency.
- Partly replaces ADR 0002 and ADR 0003 on where the settings live. Their rules (second yes before automatic merge; base branch only; no fallback review) stay.
- No code lands with this ADR. Split by script: settings reader, local store, `board.sh` and `move.sh` backends, init's board question, the page.
