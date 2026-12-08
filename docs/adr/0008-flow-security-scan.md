# 0008. The verify agent scans dependency and Dockerfile changes with trivy

Status: accepted (issue #14)

## Context

The verify stage reviews the diff and watches CI. Nothing looks for vulnerable dependencies or insecure container setup. Only what a PR adds should count: pre-existing findings are not that PR's work.

## Decision

- **Scanner: `trivy`.** One binary covers Go, npm and the other manifests quick merge knows, plus Dockerfile checks, and prints JSON a script can compare. The `cve-scanner` skill is an agent's reading, not repeatable, and not part of this plugin; `security-review` reviews code, not dependencies.
- **`security-scan.sh` runs only** when the diff touches a dependency manifest, lockfile or Dockerfile. It scans only those files, as committed, so a PR can't bring its own `trivy.yaml` or `.trivyignore`. Inline `trivy:` and `tfsec:` comments, every ignore form, are disarmed in the copies.
- **New means absent from the merge base and from the base branch's tip.** A finding is its file and ID (and package), counted. Versions and line numbers don't make it new.
- **High and Critical block `flow/review`** until fixed. Lower ones are listed in the PR body.
- **Acceptance is the maintainer merging the PR themselves**, over the failed status. Nothing the flow reads accepts a finding. A `security accept: <ID>` PR comment was tried and dropped: agents post with the maintainer's account, so an agent could write it and unblock itself, with only prose to stop it.
- **`trivy` missing: skip, say so, don't block.** The plugin installs nothing, and a repo without `trivy` must keep working. The PR body and review comment carry `security scan skipped: trivy not installed`.
- **`trivy` failing: block.** A non-zero exit, no report, or a logged error on any side is a `failure`, never a clean scan.
- **Quick merge sends a Dockerfile change to the human**, scanned or not.

## Consequences

- A machine without `trivy` merges unscanned dependency changes after the human's look, as before.
- A `Dockerfile.*` that is a template trivy can't parse fails every scan until renamed.
- A renamed file's old findings look new.
- `trivy` reads no manifest without versions (a `package.json` with no lockfile) and skips a corrupt lockfile silently.
- A finding the maintainer would accept leaves `flow/review` at `failure`, so quick merge never offers that PR.
- A PR that repairs or deletes a file trivy couldn't parse on the base fails too: that file has no baseline.
- Quick merge goes by file name, so a change to only the target of a symlinked Dockerfile passes it; with `trivy` installed the scan still runs and a High or Critical finding fails `flow/review`, without it nothing checks that change.
