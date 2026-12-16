# Clear session

Rule zero means a new issue needs none of this session's chat. When to offer it: [clear session](../SKILL.md#clear-session). "Still running" is the same check as [pickup](../../pickup/SKILL.md)'s first guard: a clear would drop the pending report.

Picking it moves no card and posts nothing: say in one line that the session is being cleared and the next `/flow` starts fresh, then make `clear_session` with `session_id: "self"` the last call of the turn. Refused (pinned, Remote Control) → say so and route again, without "Clear session".
