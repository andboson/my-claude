#!/usr/bin/env bash
# The verify agent's security scan of PR M: when the checked-out PR branch changes
# a dependency manifest, lockfile or Dockerfile, runs trivy on those files at the
# head and on the base branch, and prints only what the PR adds. Output, one of:
#   security scan: nothing to scan
#   security scan skipped: trivy not installed
#   security scan: trivy, then "severity · description" lines or "None."
#   failure: <reason> (exit 1)
# Nothing on the PR accepts a finding (ADR 0008), so its text is never read.
# "deps" and "dockerfiles" filter the paths on stdin to those files; quick-merge.sh
# uses them too.
# Usage: security-scan.sh M | security-scan.sh deps|dockerfiles <paths
# ponytail: trivy reads no manifest without versions (a package.json with no lockfile)
# and skips a corrupt lockfile silently; compare its parsed targets to the files if
# that lets something through
set -euo pipefail
# names are bytes: in a UTF-8 locale grep and sed skip a line holding an invalid one
export LC_ALL=C

deps() { grep -iE '(^|/)(go\.(mod|sum)|package\.json|[^/]*lock[^/]*\.(json|yaml|yml|toml)|[^/]*\.lock|[^/]*\.lockfile|Cargo\.toml|pyproject\.toml|requirements[^/]*\.txt|Pipfile|Gemfile|composer\.json|pom\.xml|build\.gradle[^/]*)$' || true; }
# case matters here, so that docs/dockerfile.md is not a Dockerfile; *.dockerignore
# is BuildKit's ignore file
dockerfiles() { grep -E '(^|/)(Dockerfile(\.[^/]*)?|dockerfile|[^/]*\.[Dd]ockerfile|Containerfile)$' | grep -v '\.dockerignore$' || true; }
scanned() { local paths; paths=$(cat); { deps <<<"$paths"; dockerfiles <<<"$paths"; } }
case ${1:-} in deps | dockerfiles) "$1"; exit ;; esac
(($# == 1)) || { echo "usage: security-scan.sh M" >&2; exit 2; }
m=$1
die() { echo "failure: $*"; exit 1; }

base=$(gh pr view "$m" --json baseRefName --jq .baseRefName) || die "cannot read PR #$m"
# an explicit refspec: a single-branch clone would not update origin/$base
{ git fetch -q origin "+refs/heads/$base:refs/remotes/origin/$base" &&
  git rev-parse -q --verify "origin/$base" >/dev/null; } || die "cannot fetch the base branch $base"
fork=$(git merge-base "origin/$base" HEAD) || die "no merge base with origin/$base"
# -z: git quotes odd names otherwise, and a quoted name matches no filter
changed=$(git diff -z --no-renames --name-only "$fork" HEAD | tr '\0' '\n') || die "cannot diff against origin/$base"
# target REV:PATH: the object it leads to, symlinks followed; "none" for a link that
# leads nowhere, "missing" for no such object. git's answer repeats REV in both, so it
# can't be compared as is
target() {
  local info
  info=$(git cat-file --batch-check --follow-symlinks <<<"$1") || return
  info=${info%%$'\n'*}
  case $info in
    *" blob "* | *" tree "*) echo "${info%% *}" ;;
    *" missing") echo missing ;;
    *) echo none ;;
  esac
}
# a link with a scanned name changes when its target does, though its name is not in the diff
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
# a file, so that a listing git can't finish fails the scan
git ls-tree -r -z --full-tree HEAD >"$tmp/entries" || die "cannot list the links on the PR head"
while IFS= read -r -d '' entry; do
  f=${entry#*$'\t'}
  [[ $entry == "120000 "* && -n $(scanned <<<"$f") ]] || continue
  # cat-file reads lines: count such a link as changed, so the scan refuses its name
  [[ $f != *$'\n'* ]] || { changed+=$'\n'$f; continue; }
  now=$(target "HEAD:$f") || die "cannot read $f on the PR head"
  # an unreadable target is scanned too, and fails there
  [[ $now != missing && $now == "$(target "$fork:$f")" ]] || changed+=$'\n'$f
done <"$tmp/entries"
[[ -n $(scanned <<<"$changed") ]] || { echo "security scan: nothing to scan"; exit 0; }
command -v trivy >/dev/null || { echo "security scan skipped: trivy not installed"; exit 0; }

# the names are read as lines, so one holding a newline can't be told apart: refuse it
for rev in HEAD "$fork" "origin/$base"; do
  newlines=$(git ls-tree -r -z --full-tree --name-only "$rev" | tr -dc '\n' | wc -c) || die "cannot list the files on $rev"
  ((newlines == 0)) || die "a file name holds a newline"
done

db=()
# scan REV NAME LABEL: trivy's report on REV's manifests and Dockerfiles in $tmp/NAME.json
scan() {
  local f files mode oid error rc=0 dir=$tmp/$2
  mkdir "$dir"
  # committed files only, and only these: no trivy.yaml or .trivyignore from the PR
  files=$(git ls-tree -r -z --full-tree --name-only "$1" | tr '\0' '\n' | scanned) || die "cannot list the files on $3"
  while IFS= read -r f; do
    [[ -n $f ]] || continue
    read -r mode _ oid _ <<<"$(git --literal-pathspecs ls-tree --full-tree "$1" -- "$f")"
    case $mode in
      100*) ;;
      120000)
        oid=$(target "$1:$f") || die "cannot read $f on $3"
        [[ $oid != none ]] || continue # a link to no file in the repo
        [[ $oid != missing ]] || die "cannot read $f on $3"
        [[ $(git cat-file -t "$oid") == blob ]] || continue # a link to a directory
        ;;
      160000) continue ;; # a submodule, not a file
      *) die "cannot read $f on $3" ;;
    esac
    mkdir -p "$dir/$(dirname -- "$f")"
    # no inline ignores either: on every side, so the sides stay comparable
    git cat-file blob "$oid" | sed -E 's/(trivy|tfsec):([^ ]*ignore)/\1-kept:\2/g' >"$dir/$f" || die "cannot read $f on $3"
  done <<<"$files"
  (cd "$dir" && trivy fs --scanners vuln,misconfig --misconfig-scanners dockerfile --include-dev-deps \
    --file-patterns 'pip:(?i)requirements[^/]*\.txt' --file-patterns 'dockerfile:(^|/)dockerfile$' \
    --format json --no-progress --skip-version-check ${db[@]+"${db[@]}"} .) >"$dir.json" 2>"$dir.log" || rc=$?
  ((rc == 0)) || die "trivy failed on $3 (exit $rc)"
  jq -e .SchemaVersion "$dir.json" >/dev/null 2>&1 || die "trivy printed no report for $3"
  # trivy exits 0 on a file it can't parse, and only logs it. On a base side too: with
  # no baseline for that file, its old findings would be reported as the PR's
  error=$(grep -m1 -E $'\t(ERROR|FATAL)\t' "$dir.log" | cut -f3- || true)
  [[ -z $error ]] || die "trivy could not read every file on $3: $error"
  db=(--skip-db-update) # one database for every side of the comparison
}
scan HEAD head "the PR head"
# the merge base says what was there before the PR; the base tip, what is there anyway
scan "$fork" fork "the merge base"
bases=("$tmp/fork.json")
if [[ $fork != $(git rev-parse "origin/$base") ]]; then
  scan "origin/$base" tip "the base branch"
  bases+=("$tmp/tip.json")
fi

# ponytail: a finding is its file and ID (and package), counted, since versions and
# line numbers move; a renamed file's old findings therefore look new
out=$(jq -rs '
  def findings: [.Results[]? | .Target as $t
    | ([.Vulnerabilities[]? | {k: [$t, .PkgName, .VulnerabilityID], s: .Severity,
          d: "\(.VulnerabilityID) \(.PkgName) \(.InstalledVersion) in \($t)\(if (.FixedVersion // "") != "" then " (fixed in \(.FixedVersion))" else "" end)"}]
        | unique_by(.k)[]),
      (.Misconfigurations[]? | select(.Status == "FAIL")
        | {k: [$t, .ID], s: .Severity, d: "\(.ID) in \($t): \(.Message | gsub("\\s+"; " "))"})];
  (.[0] | findings) as $head | (.[1:] | map(findings)) as $bases
  | [$head | group_by(.k)[] | .[0].k as $k
     | ([$bases[] | map(select(.k == $k)) | length] | max) as $n
     | [$bases[][] | select(.k == $k) | .d] as $old
     | sort_by(.d | IN($old[])) | .[:([length - $n, 0] | max)][]]
  | sort_by(.s as $s | ["CRITICAL", "HIGH", "MEDIUM", "LOW"] | index($s) // 4)[]
  | "\(.s | ascii_downcase) · \(.d)"
' "$tmp/head.json" "${bases[@]}") || die "cannot compare the trivy reports"
printf 'security scan: trivy\n%s\n' "${out:-None.}"
