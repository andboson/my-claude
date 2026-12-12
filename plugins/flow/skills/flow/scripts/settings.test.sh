#!/usr/bin/env bash
# Tests settings.sh's readers directly: yml_value and setting_from.
# Run: ./settings.test.sh
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/settings.sh"
fail=0
check() { [[ $2 == "$3" ]] || { echo "FAIL $1: got [$2], want [$3]"; fail=1; }; }

# yml_value: first key wins; CRLF, comments, blank lines and trailing spaces are dropped
yml=$'# flow\r\n\r\nboard: github\r\nreview_command: reviewer -p --tools ""  # why\r\nreview_command: other\r\nempty: \r\nonly: # comment\r\n'
check "value" "$(yml_value review_command <<<"$yml")" 'reviewer -p --tools ""'
check "other key" "$(yml_value board <<<"$yml")" github
check "empty" "$(yml_value empty <<<"$yml")" ''
check "comment only" "$(yml_value only <<<"$yml")" ''
check "absent" "$(yml_value nope <<<"$yml")" ''
check "prefix is not the key" "$(yml_value review <<<"$yml")" ''
check "hash inside a word" "$(yml_value k <<<'k: a#b')" 'a#b'

# setting_from KEY YML AGENTS CLAUDE: the file wins, the old line is the fallback
auto=$'x\r\nflow quick merge: automatic\r\n'
check "qm yml" "$(setting_from quick_merge 'quick_merge: automatic' '' '')" automatic
check "qm old, AGENTS" "$(setting_from quick_merge '' "$auto" '')" automatic
check "qm old, CLAUDE" "$(setting_from quick_merge '' '' "$auto")" automatic
check "qm yml wins" "$(setting_from quick_merge 'quick_merge: suggest' "$auto" '')" ''
check "qm unknown" "$(setting_from quick_merge 'quick_merge: yes' '' '')" ''
check "qm prose" "$(setting_from quick_merge '' 'see `flow quick merge: automatic`' '')" ''
check "rc yml" "$(setting_from review_command 'review_command: a -p' '' '')" 'a -p'
check "rc old" "$(setting_from review_command '' $'flow review command: b -p\r\n' '')" 'b -p'
check "rc old is AGENTS only" "$(setting_from review_command '' '' 'flow review command: b -p')" ''
check "rc yml wins" "$(setting_from review_command 'review_command: a' 'flow review command: b' '')" a
check "rc fallback when key lacks" "$(setting_from review_command 'board: local' 'flow review command: b' '')" b
check "quoted" "$(yml_value k <<<'k: "a b"')" 'a b'
check "single quoted" "$(yml_value k <<<"k: 'a'")" 'a'
check "bom" "$(yml_value k <<<$'\xEF\xBB\xBFk: v')" v
check "rc empty key switches the old line off" "$(setting_from review_command 'review_command:' 'flow review command: b' '')" ''
check "qm quoted" "$(setting_from quick_merge 'quick_merge: "automatic"' '' '')" automatic

# the local override (ADR 0015) wins in both readers, a key it lacks falls through, and an empty key counts
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
(cd "$t" && git init -q && printf 'review_command: repo-cmd\nreview_timeout: 5\n' >.flow.yml &&
  git add . && git -c user.name=t -c user.email=t@t commit -qm c && mkdir .git/andboson-flow &&
  printf 'review_command: local-cmd\nquick_merge:\n' >.git/andboson-flow/flow.yml)
check "override tree" "$(cd "$t" && tree_setting "$t" review_command)" local-cmd
check "override base" "$(cd "$t" && base_setting HEAD review_command)" local-cmd
check "override falls through" "$(cd "$t" && base_setting HEAD review_timeout)" 5
check "override empty" "$(cd "$t" && tree_setting "$t" quick_merge)" ''

((fail)) && exit 1
echo "all settings tests passed"
