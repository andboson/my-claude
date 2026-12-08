# Build

Rule zero: the build runs in a fresh agent; the brief is all it needs. A verify agent this session started still running shares this checkout: say so, don't build, and end the turn; route again when it reports. Otherwise call the Agent tool (`general-purpose`, foreground) with the working directory, the absolute path of the plugin's `skills` directory (the parent of this flow skill's) as `<flow-skills>`, and this brief:

> Call the Skill tool with `flow:implement` and `#N`. If that name isn't found, read `<flow-skills>/implement/SKILL.md` and follow it, never a bare `implement`; for any other skill name that isn't found, follow `<flow-skills>/flow/references/skill-names.md`. You were started by `/flow` as its subagent: skip the Review step, never ask the human; when something blocks you or you're looping, follow the skill's "Blocked" section. Don't start a verify agent. Report: branch, PR number, each acceptance criterion with the test that covers it, and anything left undone.

When it returns, relay the report in a few lines. A PR was opened or updated → start the [verify agent](verify-agent.md) on it. Blocked → the issue now reads `blocked` (`needs-info` plus a `Blocked:` comment), so routing shows its question. Either way, route again from step 1; in [pickup](../../pickup/SKILL.md), go to its Report instead.
