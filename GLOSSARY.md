# flow

The issue-to-merge process the `flow` plugin runs on GitHub: an issue moves through states from untriaged to merged, with two human gates and everything else done by agents.

## Work and its record

**Issue**:
The unit of work: one GitHub issue, carrying the problem, the comments, and the one state the flow derives from it.
_Avoid_: ticket, task

**Agent brief**:
The issue comment, headed "Agent Brief", that is the contract for building the issue: current and desired behavior, acceptance criteria, out of scope.
_Avoid_: spec, plan, description

**Acceptance criteria (AC)**:
The testable statements in the agent brief that say when this issue is done; they cover this issue only.
_Avoid_: requirements, DoD

**Silent decision**:
A choice the brief makes that the issue doesn't settle, that a user or client would notice, and that a maintainer could decide the other way.
_Avoid_: assumption, open question

**Review findings**:
The PR body section listing every problem a review raised, each with its severity and whether it was fixed.

## Board

**Board**:
The GitHub Project whose `Status` column shows each issue's state to people; the order of cards within a column is the human's priority.
_Avoid_: kanban, backlog

**Card**:
An issue's entry on the board. Its column is a claim the flow checks against the evidence, never evidence itself.

**Drift**:
A card whose column doesn't match the state the evidence gives.

## States and gates

**State**:
Where an issue stands in the flow, derived from the issue, its labels and its PRs: `new`, `shaping`, `blocked`, `ready`, `building`, `verifying`, `awaiting-merge`, `done`, `rejected`.
_Avoid_: status (that's the board's column), stage

**Stage**:
A step of work that moves an issue out of a state: triage, shape, spec (spec lane only), build, verify, ship, learn.

**Ready**:
The state of an issue whose agent brief the human approved, so an agent may build it.
_Avoid_: "ready for review" (a PR property, not a state)

**Gate**:
A transition only a human can pass: approving the brief (`shaping` → `ready`) and merging (`awaiting-merge` → `done`). A repo in automatic quick-merge mode has passed the merge gate in advance, for PRs that pass quick merge only.
_Avoid_: checkpoint, approval step

**Definition of ready**:
What an issue needs before it leaves `shaping`: an agent brief, the glossary's terms, a planned CHANGELOG entry or ADR where needed, and a lane.

**Lane**:
How much an issue's work is split: **small** (one issue, one PR) or **spec** (a parent issue with sub-issues).
_Avoid_: track, size

**Shaping**:
Settling what an issue leaves open, through questions with suggested answers or a grilling session, until the brief can be written.
_Avoid_: refinement, grooming

**Blocked**:
The state of an issue waiting on a person's answer, marked by `needs-info` and a `Blocked:` comment.

**WIP limit**:
The cap on issues in a state that costs human attention (`awaiting-merge`, `shaping`); the flow's skill sets the numbers.

## Agents and review

**Router**:
The `/flow` skill: it reads state, fixes drift, checks the exit criterion and offers the next transitions. It builds nothing itself.

**Build agent**:
A fresh agent that implements one ready issue from its brief and opens the PR.

**Verify agent**:
The background agent that independently reviews a PR, fixes what it finds, sets `flow/review` and drives CI to green.
_Avoid_: CI watcher (its predecessor)

**Independent review**:
The verify agent's review, done without the build's chat: by its own review skill, or by the repo's external review command (the line `flow review command: <command>` in AGENTS.md). The build's own review is a **self-review**; a human's is a **human review**.
_Avoid_: "review" on its own when it's unclear which

**Quick merge**:
The merge of a PR the agent may run on the human's pick, allowed only when the PR is awaiting merge, has a small blast radius and is a two-way door. In automatic mode the agent runs it without the pick.

**Quick-merge mode**:
`suggest` (the default: flow offers the merge) or `automatic` (flow merges every PR that passes quick merge and comments on it). Set to `automatic` by the line `flow quick merge: automatic` in the repo's AGENTS.md or CLAUDE.md; that line is the human's standing yes.

**Blast radius**:
How much could break before anyone notices, judged by what a PR touches (CI config, dependencies, Dockerfiles, migrations), not its size.

**Two-way door**:
A PR a single revert fully undoes: no breaking change, no migration, no release triggered by the merge.

**Retro**:
The weekly look back that turns review findings and blockers seen twice or more into proposed issues.
_Avoid_: postmortem
