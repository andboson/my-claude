# Writing Agent Briefs

An agent brief is a structured comment posted on a GitHub issue when it moves to `ready`. It is the authoritative specification an AFK agent works from. The original body and discussion are context: the agent brief is the contract.

The brief states **what the agent should do**. For an issue, that's building the change from nothing. For an existing PR, it's what's left to do *to the diff*: "Current behavior" describes the state of the diff, and the brief asks the agent to finish or fix it rather than build from scratch.

## Principles

### Durability over precision

The issue may sit in `ready` for days or weeks while the codebase changes. Write the brief so it stays useful when files are renamed, moved or refactored.

- **Do** describe interfaces, types and behavioral contracts, naming the types, function signatures or config shapes to look for or change.
- **Don't** reference file paths or line numbers, or assume the current structure will stay.
- **Exception:** Paths are allowed only in the optional **Where to start** line, labelled as possibly stale. It names symbols and the file each lives in today, never line numbers. Fill it from the code triage's Verify step read; leave it out when Verify read no code. A revised brief keeps the line it already has, minus any entry the revision makes irrelevant, and drops the line when no entry is left.

### Behavioral, not procedural

Describe **what** the system should do, not **how** to implement it. The agent explores the codebase fresh and makes its own implementation decisions.

- **Good:** "The `SkillConfig` type should accept an optional `schedule` field of type `CronExpression`"
- **Bad:** "Open src/types/skill.ts and add a schedule field on line 42"

### Complete acceptance criteria

The agent needs to know when it's done. Every brief has concrete, testable acceptance criteria, each independently verifiable.

- **Good:** "Running `gh issue list --label needs-triage` returns issues that have been through initial classification"
- **Bad:** "Triage should work correctly"

### Explicit scope boundaries

State what is out of scope. This keeps the agent from gold-plating or making assumptions about adjacent features.

## Template

```markdown
## Agent Brief

**Category:** bug / enhancement
**Summary:** one-line description of what needs to happen

**Current behavior:**
Describe what happens now. For bugs, this is the broken behavior.
For enhancements, this is the status quo the feature builds on.

**Desired behavior:**
Describe what should happen after the agent's work is complete.
Be specific about edge cases and error conditions.

**Key interfaces:**
- `TypeName`: what needs to change and why
- `functionName()` return type: what it currently returns vs what it should return
- Config shape: any new configuration options needed

**Where to start (hints, may be stale):** `TypeName` in `path/to/file.go`; `functionName()` in `path/to/other.go`

**Acceptance criteria:**
- [ ] Specific, testable criterion 1
- [ ] Specific, testable criterion 2
- [ ] Specific, testable criterion 3

**Out of scope:**
- Thing that should NOT be changed or addressed in this issue
- Adjacent feature that might seem related but is separate
```
