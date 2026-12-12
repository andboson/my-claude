#!/usr/bin/env bash
# Tests status.sh against a stub gh. Run: ./status.test.sh
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"
printf '#!/usr/bin/env bash\necho "$*" >%q\n' "$tmp/args" >"$tmp/bin/gh"; chmod +x "$tmp/bin/gh"
export PATH="$tmp/bin:$PATH"
cd "$tmp"; git init -q; git -c user.name=t -c user.email=t@t commit -q --allow-empty -m c
sha=$(git rev-parse HEAD); fail=0
out=$("$here/status.sh" failure "why not")
[[ $out == "flow/review failure on $sha" ]] || { echo "FAIL out: $out"; fail=1; }
grep -qF "statuses/$sha -f context=flow/review -f state=failure -f description=why not" "$tmp/args" || { echo "FAIL args: $(<"$tmp/args")"; fail=1; }
"$here/status.sh" bogus x 2>/dev/null && { echo "FAIL accepted bogus state"; fail=1; } || true
exit $fail
