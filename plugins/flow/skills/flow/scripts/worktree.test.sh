#!/usr/bin/env bash
# Tests worktree.sh on a throwaway repo with a local origin. Run: ./worktree.test.sh
set -euo pipefail
sh=$(cd "$(dirname "$0")" && pwd -P)/worktree.sh
tmp=$(cd "$(mktemp -d)" && pwd -P); trap 'rm -rf "$tmp"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t GIT_CONFIG_GLOBAL=/dev/null
fail=0
check() { local what=$1; shift; "$@" >/dev/null 2>&1 || { echo "FAIL: $what"; fail=1; }; }

git init -q --bare -b main "$tmp/origin"
git clone -q "$tmp/origin" "$tmp/repo" 2>/dev/null
cd "$tmp/repo"
git commit -q --allow-empty -m one && git push -q origin HEAD:main && git fetch -q
git push -q origin HEAD:fix/2-old
echo mine >untracked   # the user's dirty checkout must not matter

p=$("$sh" add 1)
check "path" test "$p" = "$tmp/repo/.claude/worktrees/flow-1"
check "detached at origin/main" test "$(git -C "$p" rev-parse HEAD)" = "$(git rev-parse origin/main)"
check "no branch yet" test -z "$(git -C "$p" branch --show-current)"
check "checkout's branch untouched" test "$(git branch --show-current)" = main
check "worktrees ignored" test "$(git status --porcelain)" = "?? untracked"
check "second add reuses it" test "$("$sh" add 1)" = "$p"
check "existing remote branch" test "$(git -C "$("$sh" add 2 fix/2-old)" branch --show-current)" = fix/2-old
git switch -q -c fix/3-held
check "a branch the checkout holds is refused" bash -c '! "$1" add 3 fix/3-held' _ "$sh"

check "remove clean" "$sh" remove 2
check "removed" test ! -e .claude/worktrees/flow-2
check "remove absent is fine" "$sh" remove 2
echo wip >"$p/wip"
check "remove refuses dirty" bash -c '! "$1" remove 1' _ "$sh"

"$sh" add 4 >/dev/null; d=$("$sh" add 5); echo junk >"$d/junk"
out=$("$sh" sweep 5)
check "sweep keeps unfinished dirty work" test -f "$p/wip"
check "sweep names it and its files" grep -qF "dirty 1 $p" <<<"$out"
check "sweep lists files" grep -qF '?? wip' <<<"$out"
check "sweep removes clean" test ! -e .claude/worktrees/flow-4
check "sweep removes a done issue's even if dirty" test ! -e "$d"
check "sweep reports removals" grep -qx 'removed 5' <<<"$out"
rm -rf "$p"
check "sweep with nothing left" test -z "$("$sh" sweep)"
check "no stale registrations" test "$(git worktree list | wc -l)" = 1
check "exclude written once" test "$(grep -c 'claude/worktrees' .git/info/exclude)" = 1

((fail)) || echo "all tests passed"
exit "$fail"
