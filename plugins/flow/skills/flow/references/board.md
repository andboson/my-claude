# Board

Paths like `scripts/…` are relative to the flow skill directory, one level up from this file.

- **CI and review of a PR**: `board.sh`'s CI rollup folds `flow/review` into CI, so a failed review shows there as red CI and a missing one not at all; read both from `scripts/quick-merge.sh M`'s lines.
- **`scripts/board.sh` last line** `closed: N older than 7 days` counts the issues closed over 7 days ago with their card in Done and no open PR, which it leaves out; any other old closed issue prints in full. Its `board.tsv` cache keeps every item and its item id.
- **`scripts/board.sh` brief column** after the PRs: `brief` when an open issue has a comment headed "Agent Brief" among its last 30 (the rule `review.sh` uses), else `-`. It says a brief exists, not that it is approved: that is the card's column and `needs-design`. `board.tsv` carries it as its last column.
- **`scripts/board.sh` exit 2** means it found several projects: ask the human which, and write its id where the message says.
- **`scripts/issue.sh N [SINCE]`**: the issue's body and comments. Pass the `updatedAt` you last read as `SINCE` and it prints only "unchanged" when nothing changed.
- **`scripts/move.sh N "<column>"`**: moves the card. An open issue of the repo with no card is added to the board first, and it says so (an archived card is unarchived); if the move then fails it says the card was added without a column and that running it again fixes it; with several projects it prints `board.sh`'s message; a closed issue, a PR or an unknown number is refused. An unknown column prints the real ones.
- **Different column names**: ask the human once how they map to the states, and use that for the session.
- **`scripts/retro.sh [DAYS]`**: the evidence `flow:retro` reads: merged PRs' `Review findings`, `Blocked:` issue comments and human review comments in the window.
- **`scripts/stats.sh [--since YYYY-MM-DD]`**: `/flow stats`. For issues closed as completed in the window (default 4 weeks): median, total and count per stage (refining, ready, building, verifying, awaiting merge; `-` = no data) and completed issues per ISO week; plus `Blocked:` comments posted in the window on any issue, open or closed. Changes nothing on GitHub. See [ADR 0007](../../../../../docs/adr/0007-flow-stats-data-sources.md).

## Cache

The scripts keep `andboson-flow/` in the clone's git dir: never committed, shared by its worktrees. It holds the project id, the `Status` field's option ids, the last board and each issue's text keyed by its `updatedAt`.

- The board is always live: `board.sh` costs one call, so run it every time; never route from an older `board.tsv`. For `/flow #N` with no stdout line, read #N's line from the `board.tsv` that same run just wrote; it has the item id before the title.
- Issue text is cached exactly: `issue.sh` refetches when the issue's `updatedAt` moved (any edit, comment or label bumps it), so the cache is never stale.
- CI and review come live from `board.sh` each run. Never cache them: a finishing CI run doesn't change any `updatedAt`.
- A column `move.sh` can't find makes it refetch the column ids. Any other id error (project deleted or swapped): delete the folder and run `board.sh` again.

One-time setup, in the project's Workflows settings (UI only): *Item added* → To Refine; *Auto-add* for the repo's issues; *Pull request linked to issue* → To Review; *Item closed* → Done, for issues closed outside the flow and by a merge queue (`quick-merge.sh --merge` moves its own cards). Labels `needs-design`, `needs-info` and `wontfix` exist in the repo.
