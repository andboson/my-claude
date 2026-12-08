# Skill names

Flow names skills `plugin:skill`, as Claude Code does: load them by that name. This applies only when the harness doesn't find a name (OMP):

- `flow:<skill>`: read `../../<skill>/SKILL.md`, relative to this file, and follow it. Never load the bare name: other plugins have their own `triage` and `implement`.
- Another plugin's `<plugin>:<skill>`: try the bare `<skill>`, and check by its path or source that it comes from `<plugin>` before following it. If it doesn't, or you can't tell, the skill is unavailable: say so.

A skill with `disable-model-invocation: true` in its frontmatter stays user-invoked. Where the harness enforces that, don't read it by path to get around it: give the human the line to type. `/flow init` and `/flow pickup` are already typed by the human, so the router still reads those two by path.
