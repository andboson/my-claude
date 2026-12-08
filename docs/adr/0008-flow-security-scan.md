# 0008. The verify agent scans dependency and Dockerfile changes with trivy

Status: accepted (issue #14)

## Context

The verify stage reviews the diff and watches CI. Nothing looks for vulnerable dependencies or insecure container setup. Only what a PR adds should count: pre-existing findings are not that PR's work.

## Decision

- **Scanner: `trivy`.** One binary covers Go, npm and the other manifests quick merge knows, plus Dockerfile checks, and prints JSON a script can compare. The `cve-scanner` skill is an agent's reading, not repeatable, and not part of this plugin; `security-review` reviews code, not dependencies.
- **`security-scan.sh` runs only** when the diff touches a dependency manifest, lockfile or Dockerfile. It scans only those files, as committed, so a PR can't bring its own `trivy.yaml` or `.trivyignore`. Inline `trivy:ignore` and `tfsec:ignore` comments are disarmed in the copies.
- **New means absent from the merge base and from the base branch's tip.** A finding is its file and ID (and package), counted. Versions and line numbers don't make it new.
- **High and Critical block `flow/review`** until fixed or accepted. Lower ones are listed in the PR body.
- **Acceptance** is the line `security accept: <ID>` in a PR comment by an owner, member or collaborator, so a later verify agent, which reads no chat, sees it.
- **`trivy` missing: skip, say so, don't block.** The plugin installs nothing, and a repo without `trivy` must keep working. The PR body and review comment carry `security scan skipped: trivy not installed`.
- **`trivy` failing: block.** A non-zero exit, no report, or a logged error on the head is a `failure`, never a clean scan.
- **Quick merge sends a Dockerfile change to the human**, scanned or not.

## Consequences

- A machine without `trivy` merges unscanned dependency changes after the human's look, as before.
- A `Dockerfile.*` that is a template trivy can't parse fails every scan until renamed.
- A renamed file's old findings look new.
- `trivy` reads no manifest without versions (a `package.json` with no lockfile) and skips a corrupt lockfile silently.
- An agent using the maintainer's login could write the acceptance line; the verify agent's brief forbids it.
