# 0006. Agent briefs carry stale-tolerant code hints

Status: accepted, as an experiment (issue #34)

## Context

Triage's Verify step reads the code an issue touches. The agent brief's "Durability over precision" principle forbids file paths, so that map never reaches the build agent, which explores the same files again. On mock-server, BuildIssue29 made 26 reads and 50 bash calls over 36m50s, re-reading files triage had already read.

## Decision

The brief template gets an optional line, `**Where to start (hints, may be stale):**`, after **Key interfaces**. It names types and functions with the file each lives in today, never line numbers. It is the one place the principle allows paths. Triage fills it from the code Verify read and leaves it out when Verify read none. Implement reads the hints first, checks each symbol still lives where the hint says, and searches by name when it doesn't. A wrong hint never blocks a build.

## Consequences

- A brief can carry paths that go stale. The label and implement's check keep a stale hint from costing more than a search.
- The experiment is judged by build-agent reads and duration on the next 2 builds, compared with BuildIssue29 (26 reads, 50 bash calls, 36m50s). No gain → drop the line and revert this ADR.
