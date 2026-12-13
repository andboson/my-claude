# 0006. Agent briefs carry stale-tolerant code hints

Status: accepted (issue #34). Measured in issue #73: keep.

## Context

Triage's Verify step reads the code an issue touches. The agent brief's "Durability over precision" principle forbids file paths, so that map never reaches the build agent, which explores the same files again. On mock-server, BuildIssue29 made 26 reads and 50 bash calls over 36m50s, re-reading files triage had already read.

## Decision

The brief template gets an optional line, `**Where to start (hints, may be stale):**`, after **Key interfaces**. It names types and functions with the file each lives in today, never line numbers. It is the one place the principle allows paths. Triage fills it from the code Verify read and leaves it out when Verify read none. Implement reads the hints first, checks each symbol still lives where the hint says, and searches by name when it doesn't. A wrong hint never blocks a build.

## Measurement (issue #73)

The build agents of 7 issues whose briefs carried a "Where to start" line, taken from their Claude Code session transcripts (Sonnet 5.5, 2026-12-13). Each is the first build agent on the issue, not its fix rounds. These agents read files almost only through Bash. "Reads" counts Bash calls that `cat`, `sed -n`, `head`, `tail` or `grep` files (not `issue.sh`), plus `Read` tool calls, with the chars of their output. Only one `Read` call was made: #110's, of `references/skill-names.md`, which counts as its 4th read (1.6k chars). The pre-hint builds below made none. Duration runs from the agent's first to last transcript entry.

| Build | PR | Reads (count / chars) | Bash calls (count / chars) | Duration |
|---|---|---|---|---|
| BuildIssue29 (mock-server, OMP, no hint) | none (a mock-server session; figures from issue #34) | 26 / 69k | 50 / 82k | 36m50s |
| #110 | #115 | 4 / 15k | 6 / 18k | 1m58s |
| #111 | #116 | 4 / 16k | 7 / 20k | 2m05s |
| #117 | #118 | 7 / 33k | 15 / 42k | 2m39s |
| #108 | #119 | 5 / 19k | 7 / 23k | 2m01s |
| #109 | #120 | 5 / 12k | 7 / 16k | 2m02s |
| #113 | #122 | 2 / 8k | 12 / 33k | 3m50s |
| #112 | #123 | 14 / 72k | 34 / 84k | 4m45s |
| Median of the 7 | | 5 / 16k | 7 / 23k | 2m05s |

The comparison with BuildIssue29 is not like-for-like: a different repo, harness (OMP against Claude Code), model and task size, and a different meaning of "read". It says only that these builds were far cheaper than that one.

A closer control is the 4 builds just before the hint existed, in this repo and harness, measured the same way. They ran on Opus 5.5, so the model differs too.

| Build | PR | Reads (count / chars) | Bash calls (count / chars) | Duration |
|---|---|---|---|---|
| #33 | #66 | 8 / 33k | 13 / 36k | 2m07s |
| #34 | #72 | 6 / 26k | 10 / 31k | 1m36s |
| #35 | #69 | 3 / 21k | 9 / 25k | 1m38s |
| #36 | #74 | 6 / 19k | 16 / 27k | 2m25s |
| Median of the 4 | | 6 / 24k | 11.5 / 29k | 1m53s |

Against them, the hinted builds ran fewer bash calls (7 against 11.5) and read fewer chars (16k against 24k), with 5 reads against 6. They were slightly slower (2m05s against 1m53s). In 6 of 7 builds the first file reads were on hinted files. #112, the one outlier, had the vaguest hint ("the verify-agent reference and the Verify agent section") and the largest change. No transcript shows a search for a moved symbol, so the "may be stale" fallback was not exercised.

## Consequences

- A brief can carry paths that go stale. The label and implement's check keep a stale hint from costing more than a search.
- The hint cost one optional line, and no build was hurt by it. The hinted builds ran on Sonnet 5.5 and the control builds on Opus 5.5, so the hint effect cannot be told apart from the model effect, and the sample is small. The keep verdict rests on the low cost of the line, not on a measured gain. A like-for-like rerun would be needed to show one, and it is out of scope.
- Verdict: keep the hints as they are. No rerun is scheduled. Reopen this ADR if a later build or retro shows a hinted brief costing more than the same work without one.
