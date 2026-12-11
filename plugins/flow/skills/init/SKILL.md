---
name: init
description: Sets a repo up for the flow. Audits it quickly for agent steering files, an architecture doc, a glossary, their staleness, and a GitHub Project board with the flow's Status columns and labels, prints one pass/fail line per check, then offers to fix each gap and writes only what you accept. In OMP, which has no `/flow:init`, type `/skill:flow init`.
disable-model-invocation: true
---

# Init

Gets the current repo ready for [the flow](../flow/SKILL.md#the-flow). Every write waits for the human's yes to that one gap; a passing check is never touched, except the quick-merge mode and the review command, which are choices rather than gaps. Run the script with its path relative to this skill's directory.

1. **Audit.** Run `../flow/scripts/init.sh`. It is read-only and prints one line per check, `pass|fail <check>: <detail>`; file names match in any case:
   - `steering`: any of AGENTS.md, CLAUDE.md, llms.md, .cursorrules, .github/copilot-instructions.md;
   - `architecture`: ARCHITECTURE.md or docs/architecture*;
   - `glossary`: GLOSSARY.md or GLOSSARY-MAP.md;
   - `stale <file>`: one per doc found above; fails on paths the doc names that no longer exist (`missing`) and top-level directories it never mentions (`undocumented`; not checked for a glossary or a file that only imports another, like `@AGENTS.md`);
   - `scope`: `gh` has the `project` scope;
   - `project`: one GitHub Project (v2) linked to the repo, or the one `board.sh` already cached;
   - `status`: its `Status` field holds To Refine, Todo, In Progress, To Review, Done;
   - `labels`: `needs-design`, `needs-info`, `wontfix` exist;
   - `quick merge`: always passes and carries the mode, `pass quick merge: suggest` or `pass quick merge: automatic` ([quick merge](../flow/references/quick-merge.md));
   - `review`: always passes and carries the independent review's reviewer, `pass review: built-in` or `pass review: <command>` ([verify agent](../flow/references/verify-agent.md));
   - `manual workflows`: the Project's Workflows settings, always printed, never attempted.

   Print the lines as they are. A failing script is a failed init: report its error and stop. No `fail` line → say "All checks pass; nothing to change." and stop, except that "Reviewer and merge" stays on offer: name the current mode and review command in that line and go on to step 2.
2. **Choose.** Ask one question, "What should init set up?", with these options, each label ending in its group's count of `fail` lines, like "Board (2 gaps)" or "Docs (all pass)":
   - "Everything (Recommended)": every group below.
   - "Board": the board type, a GitHub Project (v2), the only one for now; linking an existing Project or creating one; then `scope`, `project`, `status` and `labels`.
   - "Docs": `steering` (AGENTS.md, CLAUDE.md and the like), `architecture`, `glossary` and each `stale` line.
   - "Reviewer and merge": the `review` command and the `quick merge` mode.

   Text typed in "Other" picks groups by name or gives direction. Steps 3 to 6 cover only the chosen groups; a check outside them is left alone and not reported as skipped.
3. **Ask.** One question per `fail` line, through the question tool (four per call, the rest in the next call), before any write. The question names the gap; the first option is the fix, marked "(Recommended)", the last is "Skip". "Skip" or no answer writes nothing for that check. 
   - A `fail project` line gets its own options instead: run `../flow/scripts/init.sh projects`, offer each listed Project as "Link #N <title>", then "Create new Project '<repo name>'", then "Skip". With several linked Projects, offer just those.
   - Ask about `status` only after the project question is settled, and drop it if the answer creates a Project (create sets the columns).
   - "Reviewer and merge" always asks both questions, whatever their current values, because they are choices, not gaps. Put the current value in the first option, "Leave as is (now: <value>)" (writes nothing), and "Skip" last. For `quick merge`, ask "When a PR passes quick merge, should flow merge it?" with "Leave as is (now: <suggest|automatic>) (Recommended)", then the other mode ("Suggest the merge" or "Merge automatically") and "Skip" (writes nothing). `pass quick merge: suggest` is the default.
   - For `review`, ask "Add an external reviewer to each PR review?" with "Leave as is (now: <built-in|command>) (Recommended)", "Built-in review" (when a command is set, this removes `review_command` from `.flow.yml` and the `flow review command:` line from AGENTS.md), `claude --model sonnet`, "Enter my own command" (a follow-up asks for it; like `omp --model <provider>/<model>` or `codex exec`; it must read a prompt on stdin and print findings on stdout) and "Skip" (writes nothing). The current value is the `pass review: built-in` or `pass review: <command>` line.
4. **Fix** each accepted gap, in this order, and nothing else (a skill name that isn't found: [skill names](../flow/references/skill-names.md)):
   - `steering`: scan the repo (README, manifest files, top-level layout, build and test commands) and draft an AGENTS.md: what the repo is, how to build, test and lint it, its layout, conventions you see in the code. Show the draft, and write it only on a second yes.
   - `architecture`: the same, as ARCHITECTURE.md: the components, what each owns, how they talk, where data lives. Show, then write on yes.
   - `glossary`: call the Skill tool with `mattpocock-skills:domain-modeling` to create or update GLOSSARY.md.
   - `stale <file>`: edit the doc: drop or correct each `missing` reference, add a line for each `undocumented` directory. Show the diff, write on yes. For GLOSSARY.md, go through `mattpocock-skills:domain-modeling`.
   - `scope`: tell the human to run `gh auth refresh -s project` (it opens a browser), then rerun init as they started it (`/flow:init`, or `/skill:flow init` in OMP). Check nothing on the board until it passes.
   - `project`: `../flow/scripts/init.sh link N` for an existing Project, or `../flow/scripts/init.sh create` for a new one named after the repo, with the five Status columns. Either caches the project, so `board.sh` no longer asks which.
   - `status`: `../flow/scripts/init.sh options` adds the missing columns, keeping existing ones and their cards.
   - `labels`: `../flow/scripts/init.sh labels` creates the missing ones and leaves the rest alone.
   - `review`, on a command: check with `(cd "$(mktemp -d)" && command -v <first word>)` that its first word is on `PATH`, since the command runs outside the repo (a relative path like `./scripts/review` fails); if not, say so and write nothing. `.flow.yml` already sets `review_command`: it wins over AGENTS.md, so change that line instead. Otherwise show the exact line, `flow review command: <command>`, say that the verify agent will run that command on every PR, in addition to the built-in review, and write it only on a second yes: on its own line, no backticks or bullet, appended to AGENTS.md (created if missing; no other file counts). Say that it takes effect for any branch that has the line.
   - `quick merge`, on "Merge automatically": say that flow will then merge every PR that passes quick merge without asking, and ask for a second yes. On it, append the line `flow quick merge: automatic` on its own, no backticks or bullet, to AGENTS.md if it exists, otherwise CLAUDE.md, otherwise a new AGENTS.md. Say that it takes effect for any branch that has the line, and for every PR once it is on the default branch, through a PR.
5. **Land.** Init writes to the working tree only. Never commit or push on the default branch, even when asked to "commit and push": branch (`feat/init-flow-setup`), commit and open a PR through `andboson:pr` ([rules](../flow/SKILL.md#rules)), then say the PR is the step that puts a written line on the default branch. Commit only the files init wrote.
6. **Report** what changed, each skipped gap, and, when the board was chosen, the `manual workflows` line as steps for the human: in the Project's Workflows settings, *Item added* → To Refine, *Auto-add* for the repo's issues, *Pull request linked to issue* → To Review, *Item closed* → Done.

Done when the groups are chosen and, within them, every `fail` line, and, when "Reviewer and merge" is chosen, both its questions, has been put to the human, and each accepted fix is written.
