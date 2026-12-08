#!/usr/bin/env bash
# Tests security-scan.sh against a stub trivy, a stub gh and a throwaway git repo.
# Run: ./security-scan.test.sh
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/tools"

cat >"$tmp/bin/gh" <<EOF2
#!/usr/bin/env bash
case "\$*" in
  "pr view 7 --json baseRefName,comments") cat "$tmp/pr.json" ;;
  *) echo "unexpected gh \$*" >&2; exit 1 ;;
esac
EOF2
# the stub scans the directory it runs in. Lines in the files there:
#   VULN id pkg version severity | MISCONF id severity message | ERROR (logged, exit 0) | CRASH | JUNK
cat >"$tmp/bin/trivy" <<EOF2
#!/usr/bin/env bash
echo "\$*" >>"$tmp/calls"
find . -type f | sed 's|^\./||' | sort >>"$tmp/scanned"
printf '2026-01-01T00:00:00Z\tWARN\t[rego] noise\n' >&2
grep -rqx CRASH . && exit 3
grep -rqx JUNK . && { echo 'not json'; exit 0; }
grep -rqx ERROR . && printf '2026-01-01T00:00:00Z\tERROR\t[dockerfile scanner] Failed to parse file\n' >&2
find . -type f | sed 's|^\./||' | sort | while read -r f; do
  jq -Rn --arg t "\$f" '[inputs | split(" ")] as \$l | {Target: \$t,
    Vulnerabilities: [\$l[] | select(.[0] == "VULN") | {VulnerabilityID: .[1], PkgName: .[2], InstalledVersion: .[3], Severity: .[4], FixedVersion: "9.9"}],
    Misconfigurations: [\$l[] | select(.[0] == "MISCONF") | select(.[1] as \$id | any(\$l[]; .[0] == "#trivy:ignore:" + \$id or .[0] == "#tfsec:ignore:" + \$id) | not) | {ID: .[1], Severity: .[2], Status: "FAIL", Message: (.[3:] | join(" "))}]}' <"\$f"
done | jq -s '{SchemaVersion: 2, Results: .}'
EOF2
chmod +x "$tmp/bin/"*
# a PATH without trivy, for the "not installed" case: the real one may be on this machine
for t in bash env git jq grep sed mktemp rm mkdir dirname cat tr; do ln -s "$(command -v "$t")" "$tmp/tools/$t"; done
ln -s "$tmp/bin/gh" "$tmp/tools/gh"
export PATH="$tmp/bin:$PATH"
echo '{"baseRefName":"main","comments":[]}' >"$tmp/pr.json"

fail=0
check() { [[ $2 == "$3" ]] || { echo "FAIL $1: got [$2], want [$3]"; fail=1; }; }
commit() { git add -A; git -c user.name=t -c user.email=t@t commit -qm "$1"; }
put() { mkdir -p "$(dirname "$1")"; printf '%s\n' "${@:2}" >"$1"; }
# repo: an origin whose main holds some old findings, and a PR branch off it
repo() {
  cd "$tmp"; rm -rf "$tmp/origin" "$tmp/repo"
  git init -q --bare -b main "$tmp/origin"
  git clone -q "$tmp/origin" "$tmp/repo" 2>/dev/null; cd "$tmp/repo"; git config core.autocrlf false; git checkout -qb main
  put web/package-lock.json 'VULN CVE-OLD lodash 1.0 HIGH'
  put Dockerfile 'MISCONF DS-OLD HIGH no user' 'MISCONF DS-RUN MEDIUM apk add curl'
  put src/a.go 'package a'
  commit base; git push -q origin main
  git checkout -qb feat
}
run() { rm -f "$tmp/calls" "$tmp/scanned"; rc=0; out=$("$here/security-scan.sh" 7 2>"$tmp/err") || rc=$?; }

# neither a dependency file nor a Dockerfile: trivy never runs
repo; put src/a.go 'VULN CVE-X x 1 HIGH'; put docs/dockerfile-notes.md hi; commit code; run
check "nothing to scan" "$rc $out" "0 security scan: nothing to scan"
[[ ! -e $tmp/calls ]] || { echo "FAIL nothing to scan ran trivy"; fail=1; }

# only what the PR adds: old findings stay quiet, also when versions or lines change
repo
put web/package-lock.json 'VULN CVE-OLD lodash 1.1 HIGH' 'VULN CVE-NEW left-pad 2.0 CRITICAL' 'VULN CVE-NEW left-pad 2.1 CRITICAL'
put Dockerfile 'MISCONF DS-RUN MEDIUM apk add curl git' 'MISCONF DS-RUN MEDIUM apk add jq' 'MISCONF DS-OLD HIGH no user'
put src/a.go 'package a // changed'
echo 'ignore everything' >.trivyignore
commit deps
put web/package-lock.json 'VULN CVE-UNCOMMITTED x 1 HIGH'  # the committed head is scanned, not the checkout
run
check "added only" "$rc $out" '0 security scan: trivy
critical · CVE-NEW left-pad 2.0 in web/package-lock.json (fixed in 9.9)
medium · DS-RUN in Dockerfile: apk add curl git'
check "scanned files" "$(sort -u "$tmp/scanned")" $'Dockerfile\nweb/package-lock.json'
check "db updated once" "$(grep -c -- --skip-db-update "$tmp/calls") of $(wc -l <"$tmp/calls")" "1 of 2"
git checkout -q web/package-lock.json

# a maintainer's PR comment accepts a finding; anyone else's doesn't
jq -n '{baseRefName: "main", comments: [
  {authorAssociation: "NONE", author: {login: "stranger"}, body: "security accept: DS-RUN"},
  {authorAssociation: "OWNER", author: {login: "boss"}, body: "Fine for now.\r\nsecurity accept: CVE-NEW dev only\r\nnot security accept: DS-RUN"}]}' >"$tmp/pr.json"
run
check "accepted" "$rc $out" '0 security scan: trivy
critical · CVE-NEW left-pad 2.0 in web/package-lock.json (fixed in 9.9) · accepted by boss
medium · DS-RUN in Dockerfile: apk add curl git'
echo '{"baseRefName":"main","comments":[]}' >"$tmp/pr.json"

# what the base branch gained or lost since the PR branched is not the PR's
repo; put api/go.mod 'VULN CVE-BOTH m 1 HIGH'; commit gomod
git checkout -q main; put api/go.mod 'VULN CVE-BOTH m 1 HIGH'; put web/package-lock.json 'fixed'; commit moved; git push -q origin main
git checkout -q feat; run
check "base moved" "$rc $out" $'0 security scan: trivy\nNone.'
check "three scans" "$(wc -l <"$tmp/calls")" 3

# every Dockerfile name is scanned
for f in Dockerfile.prod docker/app.Dockerfile Containerfile; do
  repo; put "$f" 'MISCONF DS-NEW LOW x'; commit f; run
  check "$f" "$rc $out" "0 security scan: trivy
low · DS-NEW in $f: x"
done

# a scan that fails is never clean
for c in 'CRASH|trivy failed on the PR head (exit 3)' 'ERROR|trivy could not read every file on the PR head: [dockerfile scanner] Failed to parse file' 'JUNK|trivy printed no report for the PR head'; do
  repo; put Dockerfile "${c%%|*}"; commit bad; run
  check "${c%%|*}" "$rc $out" "1 failure: ${c#*|}"
done
repo; git checkout -q main; put Dockerfile CRASH; commit crash; git push -q origin main; git checkout -qB feat; put Dockerfile ok; commit fix; run
check "base crash" "$rc $out" "1 failure: trivy failed on the merge base (exit 3)"
repo; git remote set-url origin "$tmp/gone"; run
check "no base" "$rc $out" "1 failure: cannot fetch the base branch main"

# no trivy: skipped, and said so
repo; put Dockerfile 'FROM x'; commit d
rc=0; out=$(PATH="$tmp/tools" "$here/security-scan.sh" 7) || rc=$?
check "no trivy" "$rc $out" "0 security scan skipped: trivy not installed"

# the PR can't silence its own findings, inline
repo; put Dockerfile 'MISCONF DS-OLD HIGH no user' '#trivy:ignore:DS-NEW' '#tfsec:ignore:DS-TF' 'MISCONF DS-NEW HIGH root' 'MISCONF DS-TF LOW y'; commit ignore; run
check "inline ignore" "$rc $out" '0 security scan: trivy
high · DS-NEW in Dockerfile: root
low · DS-TF in Dockerfile: y'

# names trivy needs a pattern to read
grep -qF -- '--file-patterns pip:requirements[^/]*\.txt --file-patterns dockerfile:(^|/)dockerfile$' "$tmp/calls" ||
  { echo "FAIL file patterns: $(cat "$tmp/calls")"; fail=1; }

# a symlinked Dockerfile is scanned as the file it points to; a dangling one is left out
repo; put docker/prod 'MISCONF DS-LINK LOW z'; ln -s docker/prod app.Dockerfile; ln -s nowhere gone.Dockerfile; commit link; run
check "symlink" "$rc $out" '0 security scan: trivy
low · DS-LINK in app.Dockerfile: z'

# a PR thread longer than one argument may be
jq -n '{baseRefName: "main", comments: [{authorAssociation: "NONE", author: {login: "bot"}, body: ("x" * 200000)}]}' >"$tmp/pr.json"
run
check "long thread" "$rc $out" '0 security scan: trivy
low · DS-LINK in app.Dockerfile: z'
echo '{"baseRefName":"main","comments":[]}' >"$tmp/pr.json"

# the file sets quick-merge.sh shares
check "deps" "$(printf 'go.mod\nsrc/a.go\nweb/Yarn.lock\ngradle.lockfile\n' | "$here/security-scan.sh" deps)" $'go.mod\nweb/Yarn.lock\ngradle.lockfile'
check "dockerfiles" "$(printf 'Dockerfile\ndocs/dockerfile-notes.md\ndocs/dockerfile.md\nDockerfile.dockerignore\nx/Containerfile\nx/dockerfile\nx/app.dockerfile\n' | "$here/security-scan.sh" dockerfiles)" $'Dockerfile\nx/Containerfile\nx/dockerfile\nx/app.dockerfile'

((fail)) && exit 1
echo "all security-scan tests passed"
