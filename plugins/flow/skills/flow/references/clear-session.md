# Clear session

Rule zero means a new issue needs none of this session's chat. Wherever a choice triages #K, add "Clear session" right after it when both hold:
- this session already routed, triaged or built an issue other than #K;
- nothing it started is still running: the same check as [pickup](pickup.md)'s first guard. A clear would drop the pending report.

Picking it moves no card and posts nothing: say in one line that the session is being cleared and the next `/flow` starts fresh, then make `clear_session` with `session_id: "self"` the last call of the turn. Refused or missing (pinned, Remote Control, plain CLI) → say so and tell the human to type `/clear`.
