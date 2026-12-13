#!/usr/bin/env bash
# Tests status.sh against a stub gh. Run: ./status.test.sh
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"
printf '#!/usr/bin/env bash\nif [[ -n ${GH_FAIL:-} ]]; then echo "gh: No commit found (HTTP 422)" >&2; exit 1; fi\necho "$*" >%q\n' "$tmp/args" >"$tmp/bin/gh"; chmod +x "$tmp/bin/gh"
export PATH="$tmp/bin:$PATH"
cd "$tmp"; git init -q; git -c user.name=t -c user.email=t@t commit -q --allow-empty -m c
sha=$(git rev-parse HEAD); fail=0
out=$("$here/status.sh" failure "why not")
[[ $out == "flow/review failure on $sha" ]] || { echo "FAIL out: $out"; fail=1; }
grep -qF "statuses/$sha -f context=flow/review -f state=failure -f description=why not" "$tmp/args" || { echo "FAIL args: $(<"$tmp/args")"; fail=1; }
"$here/status.sh" bogus x 2>/dev/null && { echo "FAIL accepted bogus state"; fail=1; } || true
# an unpushed HEAD: GitHub's 422 becomes a clear failure line; with nothing ahead, gh's own error shows
git init -q --bare "$tmp/origin"; git remote add origin "$tmp/origin"; git push -q -u origin HEAD 2>/dev/null
out=$(GH_FAIL=1 "$here/status.sh" pending x 2>&1) && { echo "FAIL gh error passed"; fail=1; } || true
[[ $out == *"HTTP 422"* && $out != *unpushed* ]] || { echo "FAIL pushed head: $out"; fail=1; }
git -c user.name=t -c user.email=t@t commit -q --allow-empty -m local
out=$(GH_FAIL=1 "$here/status.sh" pending x 2>&1) && { echo "FAIL unpushed passed"; fail=1; } || true
[[ $out == "failure: HEAD $(git rev-parse HEAD) has 1 unpushed commit(s)"* ]] || { echo "FAIL unpushed head: $out"; fail=1; }
exit $fail
