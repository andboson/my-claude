#!/usr/bin/env bash
# Tests review.sh against a stub gh, a stub review command and a throwaway git repo.
# Run: ./review.test.sh
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"

cat >"$tmp/bin/gh" <<EOF2
#!/usr/bin/env bash
case "\$*" in
  "pr view 7 --json baseRefName"*) echo main ;;
  "issue view 5 --json comments"*) jq -r "\${*: -1}" "$tmp/comments.json" ;;
  *) echo "unexpected gh \$*" >&2; exit 1 ;;
esac
EOF2
# the review command: keeps its prompt and arguments, answers from $tmp/answer
cat >"$tmp/bin/reviewer" <<EOF2
#!/usr/bin/env bash
cat >"$tmp/prompt"
printf '<%s>' "\$@" >"$tmp/args"
echo run >>"$tmp/runs"
pwd >"$tmp/cwd"; ls -A >"$tmp/ls"
cat "$tmp/answer"
exit "\$(cat "$tmp/rc")"
EOF2
chmod +x "$tmp/bin/"*
export PATH="$tmp/bin:$PATH"
jq -n '{comments: [{body: "## Agent Brief\nstale AC"}, {body: "## Agent Brief\n- [ ] AC: the widget spins\n**Out of scope:** the gadget"}, {body: "chatter"}]}' >"$tmp/comments.json"

fail=0
check() { [[ $2 == "$3" ]] || { echo "FAIL $1: got [$2], want [$3]"; fail=1; }; }
has() { grep -qF -- "$2" "$1" || { echo "FAIL ${1##*/} lacks: $2"; fail=1; }; }
lacks() { ! grep -qF -- "$2" "$1" || { echo "FAIL ${1##*/} has: $2"; fail=1; }; }

commit() { git add -A; git -c user.name=t -c user.email=t@t commit -qm "$1"; }
# repo LINE [YML]: LINE in AGENTS.md and YML (printf %b) in .flow.yml on the base branch, then a PR branch with one change
repo() {
  rm -rf "$tmp/origin" "$tmp/repo" "$tmp/prompt" "$tmp/runs"
  git init -q --bare -b main "$tmp/origin"
  git clone -q "$tmp/origin" "$tmp/repo" 2>/dev/null; cd "$tmp/repo"; git config core.autocrlf false; git config core.safecrlf false; git checkout -qb main
  printf '# Repo\r\n\r\n%s\r\n' "$1" >AGENTS.md
  if [[ -n ${2:-} ]]; then printf '%b' "$2" >.flow.yml; fi
  commit base; git push -q origin main
  git checkout -qb feat; echo 'spin the widget' >widget; commit widget
}
# answer TEXT [RC]; run: sets out and rc
answer() { printf '%s' "$1" >"$tmp/answer"; echo "${2:-0}" >"$tmp/rc"; }
run() { rc=0; out=$("$here/review.sh" 5 7 2>"$tmp/err") || rc=$?; }
on='flow review command: reviewer -p --tools ""'

# a prose mention is no line, but a line the branch adds counts
repo 'Mentions `flow review command: reviewer` in prose.'
answer 'None.'; run
check "prose only" "$rc $out" "0 review: built-in"
echo "$on" >>AGENTS.md; commit "add the line"
answer 'None.'; run
check "line added on the branch" "$rc $out" $'0 review: reviewer\nNone.'

# set: one run, quoted arguments intact, prompt holds the brief, the diff and the format
repo "$on"
answer $'Here is my review.\nmajor · the widget never stops\n- **Minor** · typo in `widget`\r\n2. nit · name\nhigh · not a severity\nNone.\n'; run
check "findings" "$rc $out" '0 review: reviewer
major · the widget never stops
minor · typo in `widget`
nit · name'
check "runs" "$(wc -l <"$tmp/runs")" 1
check "args" "$(<"$tmp/args")" '<-p><--tools><>'
for t in 'AC: the widget spins' 'Out of scope:** the gadget' '+spin the widget' 'blocker, major, minor, nit' 'severity · description' 'None.'; do has "$tmp/prompt" "$t"; done
lacks "$tmp/prompt" 'stale AC'; lacks "$tmp/prompt" chatter

# the command runs in an empty directory outside the repo, removed afterwards
check "cwd outside repo" "$([[ $(<"$tmp/cwd") != "$tmp/repo"* ]] && echo ok)" ok
check "cwd empty" "$(<"$tmp/ls")" ""
[[ ! -e $(<"$tmp/cwd") ]] || { echo "FAIL cwd kept after a normal run"; fail=1; }

# the PR diff is the checked-out head's, so a fix just pushed is reviewed; the base moving on is not part of it
echo 'stop the widget' >>widget; commit fix
git checkout -q main; echo unrelated >other; commit other; git push -q origin main; git checkout -q feat
answer $'None.\n'; run
check "none" "$rc $out" $'0 review: reviewer\nNone.'
has "$tmp/prompt" '+stop the widget'; lacks "$tmp/prompt" unrelated

# a clean review phrased loosely is still clean, as retro.sh reads it
for a in None '**None.**' ' none. '; do answer "$a"; run; check "loose [$a]" "$rc $out" $'0 review: reviewer\nNone.'; done

# a colon instead of the dot is still a finding, not a clean review
answer $'Out of scope:\nNone.\n**major**: crashes\n**Nit:** name\n'; run
check "colon" "$rc $out" $'0 review: reviewer\nmajor · crashes\nnit · name'

# the user's diff settings don't change what the reviewer reads
git config diff.external true; git config color.ui always; answer 'None.'; run
has "$tmp/prompt" '+stop the widget'
git config --unset diff.external; git config --unset color.ui

# every failure: a reason, exit 1, no findings
bad() { answer "$2" "${3:-0}"; run; check "$1" "$rc $out" "1 failure: $4"; }
bad "exit status" 'major · x' 3 'review command reviewer failed (exit 3)'
printf '#!/usr/bin/env bash\necho "400 context_length_exceeded" >&2; exit 1\n' >"$tmp/bin/toobig"; chmod +x "$tmp/bin/toobig"
repo 'src' 'review_command: toobig\n'
bad "too big" 'None.' 0 "review command toobig: the diff is too big for the model's context"
repo "$on"
bad "empty output" '' 0 'review command reviewer printed nothing'
[[ ! -e $(<"$tmp/cwd") ]] || { echo "FAIL cwd kept after a failing run"; fail=1; }
bad "early kill" 'None.' 137 'review command reviewer failed (exit 137)'
repo 'src' 'review_command: slowkill\nreview_timeout: 1\n'
printf '#!/usr/bin/env bash\nsleep 20; exit 137\n' >"$tmp/bin/slowkill"; chmod +x "$tmp/bin/slowkill"
run; check "kill after 20s of 60" "$rc $out" "1 failure: review command slowkill failed (exit 137)"
repo "$on"
bad "too big on stdout" 'Prompt is too long' 1 "review command reviewer: the diff is too big for the model's context"
bad "unparseable" $'Looks good to me!\n' 0 "review command reviewer printed neither a finding nor None. (its answer: $tmp/repo/.git/andboson-flow/review-7.out)"
check "answer kept" "$(<"$tmp/repo/.git/andboson-flow/review-7.out")" 'Looks good to me!'
has "$tmp/err" 'review output: Looks good to me!'
bad "tool calls" $'<tool_call>\n<function=Bash>\n<parameter=command>\nls\n</parameter>\n</function>\n</tool_call>\n' 0 "review command reviewer answered with tool calls, not a review; use a model that answers in text (its answer: $tmp/repo/.git/andboson-flow/review-7.out)"
bad "tool calls with a finding" $'<tool_call>\n<function=Bash>\n</tool_call>\nminor · guess\n' 0 "review command reviewer answered with tool calls, not a review; use a model that answers in text (its answer: $tmp/repo/.git/andboson-flow/review-7.out)"
bad "tool_use" $'<tool_use>x</tool_use>\n' 0 "review command reviewer answered with tool calls, not a review; use a model that answers in text (its answer: $tmp/repo/.git/andboson-flow/review-7.out)"
# a failed run keeps its output too, and a good review leaves none
answer 'partial text' 3; run; check "kept on failure" "$(<"$tmp/repo/.git/andboson-flow/review-7.out")" 'partial text'
has "$tmp/err" 'review output kept:'
answer 'None.'; run; [[ ! -e $tmp/repo/.git/andboson-flow/review-7.out ]] || { echo "FAIL answer kept after a good review"; fail=1; }
# one review per PR: a live lock refuses, a dead one is taken over, and the lock goes afterwards
ln -s $$ "$tmp/repo/.git/andboson-flow/review-7.lock"
answer 'None.'; run; check "locked" "$rc $out" "1 failure: another review of PR #7 is already running (pid $$); wait for it"
ln -sfn 999999 "$tmp/repo/.git/andboson-flow/review-7.lock"; run
check "stale lock" "$rc $out" $'0 review: reviewer\nNone.'
[[ ! -e $tmp/repo/.git/andboson-flow/review-7.lock ]] || { echo "FAIL lock kept"; fail=1; }
printf '#!/usr/bin/env bash\necho "$*" >%q\nexit 124\n' "$tmp/limit" >"$tmp/bin/timeout"; chmod +x "$tmp/bin/timeout"
bad "timeout" 'None.' 0 'review command reviewer timed out after 10 minutes'
has "$tmp/limit" ' 600 bash -c reviewer'
[[ ! -e $(<"$tmp/cwd") ]] || { echo "FAIL cwd kept after a timeout"; fail=1; }

# review_timeout (minutes) comes from the current branch
repo "$on" 'review_timeout: 30\n'
printf 'review_timeout: 1\n' >.flow.yml; commit "edit timeout"
bad "long timeout" 'None.' 0 'review command reviewer timed out after 1 minutes'
has "$tmp/limit" ' 60 bash -c reviewer'
repo "$on" 'review_timeout: 10m\n'
bad "bad timeout" 'None.' 0 'review_timeout in .flow.yml must be a whole number of minutes, got 10m'
rm "$tmp/bin/timeout"

# omp and claude get the one-shot flags; a piped command and other CLIs run as written
cp "$tmp/bin/reviewer" "$tmp/bin/omp"; cp "$tmp/bin/reviewer" "$tmp/bin/claude"
repo 'src' 'review_command: omp --model x/y\n'
answer 'None.'; run
check "omp name and model" "$rc $out" $'0 review: omp (x/y)\nNone.'
check "omp flags" "$(<"$tmp/args")" '<-p><--no-tools><--no-session><--no-skills><--offline><--model><x/y>'
repo 'src' 'review_command: claude --model sonnet\n'
answer 'None.'; run
check "claude flags" "$(<"$tmp/args")" '<-p><--tools><><--strict-mcp-config><--disable-slash-commands><--no-session-persistence><--model><sonnet>'
# the model is shown only when --model gives a plain name: =, quotes and a following flag work; a variable, no flag or an env var show none
for c in 'claude --model=sonnet' 'claude --model "sonnet" -x' 'claude --model sonnet; true'; do
  repo 'src' "review_command: $c\\n"
  answer 'None.'; run
  check "model [$c]" "$rc $out" $'0 review: claude (sonnet)\nNone.'
done
for c in 'claude --model "$KEY"' 'claude' 'ANTHROPIC_MODEL=sonnet claude' 'claude --model $KEY'; do
  repo 'src' "review_command: $c\\n"
  answer 'None.'; run
  check "no model [$c]" "$rc $out" $'0 review: claude\nNone.'
done
# a pipe, redirect, comment or wrapper doesn't cost the flags
omp_flags='<-p><--no-tools><--no-session><--no-skills><--offline><--model><x>'
for c in 'omp --model x | cat' 'omp --model x 2>/dev/null' 'MODE=y env timeout 5 omp --model x'; do
  repo 'src' "review_command: $c\\n"
  answer 'None.'; run
  check "flags [$c]" "$rc $out $(<"$tmp/args")" $'0 review: omp (x)\nNone. '"$omp_flags"
done
repo 'flow review command: omp --model x # a note'
answer 'None.'; run
check "flags before a comment" "$(<"$tmp/args")" "$omp_flags"

# a relative path can't be found from the empty directory
repo 'flow review command: ./scripts/review -p'
answer 'None.'; run
check "relative path" "$rc $out" "1 failure: review command review not found; it runs outside the repo, name a command on PATH"

# review.sh check: the settings and PATH lookup only, before any diff, lock or gh call
repo 'x' 'review_command: nosuchreviewer --model m\n'
out=$("$here/review.sh" check 2>&1) && rc=0 || rc=$?
check "check missing command" "$rc $out" "1 failure: review command nosuchreviewer not found; it runs outside the repo, name a command on PATH"
printf 'review_command: reviewer --model m\n' >.flow.yml; commit yml
out=$("$here/review.sh" check 2>&1) && rc=0 || rc=$?
check "check found" "$rc ${out%%$'\n'*}" "0 review: reviewer (m)"
check "check details" "$(sed 1d <<<"$out")" "  setting: .flow.yml on HEAD
  program: $tmp/bin/reviewer
  added flags: none
  timeout: 10 min"
check "check runs nothing" "$([[ -e $tmp/runs ]] && echo ran)" ""
printf 'review_command:\n' >.flow.yml; commit unset
check "check unset" "$("$here/review.sh" check 2>&1)" "review: built-in"
# a wrapper's flags are not the program: no PATH lookup for them, the run decides
printf 'review_command: nice -n 5 reviewer\n' >.flow.yml; commit wrapper
# (the published name is the wrapper's flag: `lead` skips a bare nice only; not this check's concern)
check "check wrapper flags" "$("$here/review.sh" check 2>&1 | head -1)" "review: -n"
# check BRANCH reads origin/BRANCH, not the checked-out HEAD
git push -q origin feat 2>/dev/null; printf 'review_command: nosuchreviewer\n' >.flow.yml; commit "local only"
out=$("$here/review.sh" check feat 2>&1) && rc=0 || rc=$?
check "check branch ignores local commits" "$rc ${out%%$'\n'*}" "0 review: -n"
check "check branch source" "$(sed -n 2p <<<"$out")" "  setting: .flow.yml on origin/feat"
out=$("$here/review.sh" check nobranch 2>&1) && rc=0 || rc=$?
check "check unknown branch" "$rc $out" "1 failure: cannot fetch the branch nobranch"
# the PATH lookup also stops a normal run before the lock and the review
run; check "missing command, normal run" "$rc $out" "1 failure: review command nosuchreviewer not found; it runs outside the repo, name a command on PATH"

# env assignments stay out of the published name
repo 'flow review command: KEY="a b" MODE=x reviewer'
answer 'None.'; run
check "env name" "$rc $out" $'0 review: reviewer\nNone.'

# #81: review_command in .flow.yml on the base branch; the old AGENTS.md line is the fallback
repo 'src' 'review_command: reviewer -p --tools ""\n'
answer 'None.'; run
check "yml" "$rc $out" $'0 review: reviewer\nNone.'
check "yml args" "$(<"$tmp/args")" '<-p><--tools><>'
has "$tmp/err" "review: reviewer is reviewing a"
has "$tmp/err" "-line diff against origin/main, up to 10 min"
has "$tmp/err" "review: reviewer finished in 0m0s (exit 0)"
repo 'flow review command: other -p' 'review_command: reviewer\n'
answer 'None.'; run
check "yml wins over the old line" "$rc $out" $'0 review: reviewer\nNone.'
repo "$on" 'board: github\n'
answer 'None.'; run
check "old line when yml lacks the key" "$rc $out" $'0 review: reviewer\nNone.'
# CRLF, comments, blank lines, a trailing comment and a duplicate key (the first wins)
repo 'src' '# flow\r\n\r\nboard: github\r\nreview_command: reviewer -p # trailing\r\nreview_command: other\r\n'
answer 'None.'; run
check "yml CRLF, comments, duplicate" "$rc $out" $'0 review: reviewer\nNone.'
check "yml args trimmed" "$(<"$tmp/args")" '<-p>'
# .flow.yml is read from the current branch, so the PR's own edits count
repo 'src'
printf 'review_command: reviewer\n' >.flow.yml; commit "add yml"
answer 'None.'; run
check "yml added on the branch" "$rc $out" $'0 review: reviewer\nNone.'
repo 'src' 'review_command: other\n'
printf 'review_command: reviewer\n' >.flow.yml; commit "edit yml"
answer 'None.'; run
check "yml edited on the branch" "$rc $out" $'0 review: reviewer\nNone.'
git rm -q .flow.yml; commit "drop yml"; run
check "yml dropped on the branch" "$rc $out" "0 review: built-in"

# a single-branch clone has no origin/main yet; AGENTS.md may be a symlink
repo "$on"
git checkout -q main; git mv AGENTS.md CLAUDE.md; ln -s CLAUDE.md AGENTS.md; commit link; git push -q origin main
git checkout -q feat; git push -q origin feat
git config remote.origin.fetch '+refs/heads/feat:refs/remotes/origin/feat'; git update-ref -d refs/remotes/origin/main
run
check "single-branch, symlink" "$rc $out" $'0 review: reviewer\nNone.'

# nothing to review, or no brief: never a clean review
git checkout -q main; answer 'None.'; run
check "empty diff" "$rc $out" "1 failure: empty diff against origin/main; is the PR branch checked out?"
git checkout -q feat; echo '{"comments":[]}' >"$tmp/comments.json"; run
check "no brief" "$rc $out" "1 failure: no agent brief on issue #5"
git remote set-url origin "$tmp/gone"; run
check "no base" "$rc $out" "1 failure: cannot fetch the base branch main"

# the local override (ADR 0015) wins over the branch's .flow.yml, so a reviewer fix needs no PR
jq -n '{comments: [{body: "## Agent Brief\nAC"}]}' >"$tmp/comments.json"
repo 'src' 'review_command: nosuchreviewer\n'
mkdir -p "$tmp/repo/.git/andboson-flow"; printf 'review_command: reviewer -x\n' >"$tmp/repo/.git/andboson-flow/flow.yml"
answer 'None.'; run
check "override" "$rc $out" $'0 review: reviewer\nNone.'

# setting: the reader of the old line, kept for callers outside this repo (init.sh reads via settings.sh)
check "setting" "$(printf 'x\r\nflow review command: omp -p\r\n' | "$here/review.sh" setting)" "omp -p"

((fail)) && exit 1
echo "all review tests passed"
