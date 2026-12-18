# flow

An issue-to-merge workflow on GitHub. Setup, states and rules: [skills/flow/README.md](skills/flow/README.md). Install: the [root README](../../README.md).

| Skill | What it does |
| --- | --- |
| `/flow:flow` | The router: reads an issue's real state, fixes its board card, runs the next step you pick |
| `/flow:init` | Sets a repo up for the flow |
| `/flow:triage` | Verifies an issue and writes its agent brief |
| `/flow:implement` | Builds a ready issue test-first and opens the PR |
| `/flow:pickup` | Runs the flow unattended, one card per run |
| `/flow:retro` | Turns recurring review findings into proposed fixes |
