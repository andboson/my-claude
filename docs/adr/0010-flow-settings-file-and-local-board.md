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
quick_merge: automatic   # default: suggest
review_command: claude -p --model sonnet
```

Base branch only, as before: a PR can't change the command that reviews it. Init writes the file through a PR and moves any old AGENTS.md or CLAUDE.md lines into it. For one release the scripts read `.flow.yml` first, then the old lines.

### Local board: a total replacement

`board: local` means no GitHub at all. The local board holds what GitHub held:

- **Tickets**: body, comments (so the agent brief), labels and status, one file per ticket.
- **Transitions**: an append-only log, one timestamped line per status change. `stats.sh` and `retro` read history, not just the current column.
- **PRs and CI**: a ticket's work is a local branch. Verify records its review and test result on the ticket. Merge is a local `--no-ff` merge of that branch, never a commit on the default branch. The human still decides.

Tickets are numbered `L-12`, never `#12`. A `Closes #12` in a commit or PR body would resolve against a real GitHub issue; flow closes the local ticket itself on merge.

### Where the state lives

In the clone's git common dir, in a folder **beside** `andboson-flow/`, not inside it: that folder is a cache, deleted on an id error. Not in the working tree: every card move would be a commit on the default branch, or ride a feature branch from a worktree.

Writers (pickup, the build worktree, the verify agent, a human session) may run at once: write a temp file, then `mv` it into place; the log is appended with one `>>` per line.

### The page

The plugin ships one HTML template. A script renders a copy with the data inlined, beside the state: a page opened from `file://` usually can't fetch a sibling JSON file. Read-only at first; changes go through scripts like `move.sh`. Serving it on session start is out of scope.

## Consequences

- State is per clone. A second clone, or a cloud pickup run, sees an empty board. `board.sh` says "board: local, no state in this clone" instead of printing nothing. `ponytail:` upgrade path: keep the same files on an orphan branch (`flow/board`), which worktrees already share and a push shares with other machines.
- `.flow.yml` can be guarded with CODEOWNERS, which AGENTS.md can't be without guarding unrelated prose.
- Local mode drops `gh` as a dependency and the GitHub Project's Workflows steps; init skips them.
- Partly replaces ADR 0002 and ADR 0003 on where the settings live. Their rules (second yes before automatic merge; base branch only; no fallback review) stay.
- No code lands with this ADR. Split by script: settings reader, local store, `board.sh` and `move.sh` backends, init's board question, the page.
