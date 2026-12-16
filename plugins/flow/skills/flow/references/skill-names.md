# Skill names

Flow names skills `plugin:skill`, as Claude Code does: load them by that name. This applies only when the harness can't call skills by name (OMP has no such tool: it loads a skill with `read skill://<skill>`, where `<skill>` is the bare name, so check a bare name's source as below):

- `flow:<skill>`: read `../../<skill>/SKILL.md`, relative to this file, and follow it. Never load the bare name: other plugins have their own `triage` and `implement`.
- Another plugin's `<plugin>:<skill>`: try the bare `<skill>`, and check by its path or source that it comes from `<plugin>` before following it. If another plugin owns the bare name (`pr` is also in mattpocock-skills), look for the skill's file under `<plugin>` in the harness's skill list or its plugin directory (`find ~/.omp/plugins/cache/plugins ~/.claude/plugins -path '*/<plugin>/skills/*' -path '*/<skill>/SKILL.md'`, or the glob `*___<plugin>___*/skills/<skill>/SKILL.md`) and read that path. A plugin may nest its skills (`skills/engineering/<skill>/SKILL.md`): the `find` form matches at any depth, and the glob needs a `*/` per nesting level (`*___<plugin>___*/skills/*/<skill>/SKILL.md`). If it isn't there, or you can't tell, the skill is unavailable.
- Claude Code's built-in `code-review` has no plugin: when it isn't found, or the one found is a plugin's, it is unavailable.

An unavailable skill counts as refused: take the fallback the caller names (plain `git` and `gh` for `andboson:pr`), or else do the step yourself. Say so.

A skill with `disable-model-invocation: true` in its frontmatter stays user-invoked. Where the harness enforces that, don't read it by path to get around it: offer the line to type as a choice in the question. `/flow init` and `/flow pickup` are already typed by the human, so the router still reads those two by path.
