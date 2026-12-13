# 0006. Agent briefs carry stale-tolerant code hints

Status: accepted (issue #34). Measured in issue #73: keep.

## Context

Triage's Verify step reads the code an issue touches. The agent brief's "Durability over precision" principle forbids file paths, so that map never reaches the build agent, which explores the same files again. On mock-server, BuildIssue29 made 26 reads and 50 bash calls over 36m50s, re-reading files triage had already read.

## Decision

The brief template gets an optional line, `**Where to start (hints, may be stale):**`, after **Key interfaces**. It names types and functions with the file each lives in today, never line numbers. It is the one place the principle allows paths. Triage fills it from the code Verify read and leaves it out when Verify read none. Implement reads the hints first, checks each symbol still lives where the hint says, and searches by name when it doesn't. A wrong hint never blocks a build.

## Measurement (issue #73)

The build agents of 7 issues whose briefs carried a "Where to start" line, taken from their Claude Code session transcripts (Sonnet 5.5, 2026-12-13). Each is the first build agent on the issue, not its fix rounds. These agents made no `Read` tool calls: they read files through Bash, so "reads" counts Bash calls that `cat`, `sed -n`, `head`, `tail` or `grep` files (not `issue.sh`), with the chars of their output. Duration runs from the agent's first to last transcript entry.

| Build | PR | Reads (count / chars) | Bash calls (count / chars) | Duration |
|---|---|---|---|---|
| BuildIssue29 (mock-server, OMP, no hint) | | 26 / 69k | 50 / 82k | 36m50s |
| #110 | #115 | 3 / 14k | 6 / 18k | 1m58s |
| #111 | #116 | 4 / 16k | 7 / 20k | 2m05s |
| #117 | #118 | 7 / 33k | 15 / 42k | 2m39s |
| #108 | #119 | 5 / 19k | 7 / 23k | 2m01s |
| #109 | #120 | 5 / 12k | 7 / 16k | 2m02s |
| #113 | #122 | 2 / 8k | 12 / 33k | 3m50s |
| #112 | #123 | 14 / 72k | 34 / 84k | 4m45s |
| Median of the 7 | | 5 / 16k | 7 / 23k | 2m05s |

The comparison with BuildIssue29 is not like-for-like: a different repo, harness (OMP against Claude Code), model and task size, and a different meaning of "read". It says only that these builds were far cheaper than that one.

A closer control is the 4 builds just before the hint existed, in this repo and harness: #33 (PR #66), #34 (PR #72), #35 (PR #69) and #36 (PR #74). Their medians are 6 reads / 24k chars, 11.5 bash calls and 1m53s. They ran on Opus 5.5, so the model differs too. Against them the hinted builds read and ran a little less (5 reads / 16k, 7 bash calls) and took no less time (2m05s). In 6 of 7 builds the first file reads were on hinted files. #112, the one outlier, had the vaguest hint ("the verify-agent reference and the Verify agent section") and the largest change. No transcript shows a search for a moved symbol, so the "may be stale" fallback was not exercised.

## Consequences

- A brief can carry paths that go stale. The label and implement's check keep a stale hint from costing more than a search.
- The hint cost one optional line, and no build was hurt by it. The sample is small and confounded, so the gain is modest at best: slightly fewer reads and bash calls than the pre-hint builds, with no change in duration. A big win would have needed a like-for-like rerun, which is out of scope.
- Verdict: keep the hints as they are. Revisit if a like-for-like run shows no gain.
