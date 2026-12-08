# AGENTS.md

This repo is `my-claude`, a Claude Code plugin marketplace. It holds one mod (`session-mod`) and two skill plugins (`andboson` and `flow`). There is no application code: the work is in skills (Markdown), shell scripts and one TypeScript hooks module.

## Layout

- `.claude-plugin/marketplace.json`: the marketplace. Every plugin is listed here by name and source.
- `plugins/andboson/`: skills for Go conventions, Go review, comment cleanup, and branches, commits and PRs (`pr`).
- `plugins/flow/`: the issue-to-merge workflow on GitHub.
  - `plugins/flow/skills/flow/SKILL.md` is the router and the single source of truth for states, gates and rules.
  - `plugins/flow/skills/flow/references/` holds the router's sections that only one path reads. `skills.test.sh` caps the core `SKILL.md` at 15,000 bytes.
  - `plugins/flow/skills/flow/scripts/` holds the shell scripts the skills call; most have a `*.test.sh` next to them.
  - `triage`, `implement`, `init` and `retro` are its stages; `pickup` runs the flow unattended.
- `mods/session-mod/`: a docked session-stats pane. It is a hooks module (`mods/session-mod/hooks/register.tsx`) with tests next to it.
- `docs/adr/`: architecture decision records, numbered `NNNN-slug.md`.
- `bench/flow-compare/`: tools for comparing flow runs across harnesses. Not shipped in any plugin.

## Build, test, lint

There is no build step. Before you push:

```bash
.github/validate.sh                                   # what CI runs; needs claude, jq, yq (mikefarah)
for t in plugins/flow/skills/flow/scripts/*.test.sh; do "$t"; done
shellcheck -x -P SCRIPTDIR -S warning plugins/flow/skills/flow/scripts/*.sh   # -x follows lib.sh
```

- `validate.sh` checks every JSON file and runs `claude plugin validate --strict` on the marketplace and on each plugin.
- It also checks that each `SKILL.md` has YAML frontmatter whose `name` matches its directory, plus a `description`.
- It runs `claude plugin test` where `*.test.ts` files exist.
- CI doesn't run the `*.test.sh` scripts, so run them yourself.

After editing a plugin that is installed from this clone, run `/reload-plugins`.

## Conventions

- **Git and PRs.**
  - Go through the `andboson:pr` skill: Conventional Commits with a scope (`feat(flow): …`, `fix(flow): …`).
  - Name branches `feat/<issue>-slug` or `fix/<issue>-slug`.
  - Open one PR per issue, ready for review, with `Closes #N`.
  - Issues move through the `flow` board (GitHub Project, `Status` field).
- **Skills.**
  - A skill is a `SKILL.md` with `name` and `description` frontmatter.
  - Write plain, imperative prose with short sentences.
  - Link to the one place a rule lives (usually `plugins/flow/skills/flow/SKILL.md#…` or a file in its `references/`) instead of restating it.
  - Reference sibling scripts by a path relative to the skill directory.
  - Keep `SKILL.md` lean, since the whole file is loaded on every invocation. Move material only one path needs into a separate file.
- **Shell scripts.**
  - Start with `#!/usr/bin/env bash` and `set -euo pipefail`, then a header comment giving purpose and usage.
  - Read shared state from `lib.sh` (`$repo`, and `$dir` for the cache in the clone's git dir).
  - Keep scripts shellcheck-clean. Put `# shellcheck disable=…` with a reason where it's needed.
  - A script you add or change gets a `<name>.test.sh` that stubs `gh` and uses a throwaway repo. `board.sh`, `issue.sh` and `lib.sh` have none yet.
- **Deliberate simplifications** get a `ponytail:` comment naming the limit and how to lift it.
- **Credits.** Forks of others' skills keep a `CREDITS.md` and `metadata.credits` in the frontmatter.
- **Design choices** someone could argue get an ADR in `docs/adr/`.
