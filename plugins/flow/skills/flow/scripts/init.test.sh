#!/usr/bin/env bash
# Tests init.sh (and board.sh after a link) against a stub gh and a throwaway git repo.
# Run: ./init.test.sh
# shellcheck disable=SC2016  # backticks in the fixture docs are Markdown
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/repo"

# stub gh: logs its args to $tmp/calls, answers from $tmp/state/*
cat >"$tmp/bin/gh" <<EOF
#!/usr/bin/env bash
s=$tmp/state
echo "\$*" >>"$tmp/calls"
[[ " \$* " == *" --input - "* ]] && in=\$(cat)
case "\$*" in
  "repo view"*) echo o/r ;;
  "api -i user"*) cat "\$s/auth" ;;
  "label list"*) cat "\$s/labels" ;;
  "label create"*) ;;
  "project list"*) cat "\$s/owner-projects" ;;
  "project create"*) echo '{"number":9,"id":"PNEW"}' ;;
  "project link"*) ;;
  *projectsV2*) cat "\$s/linked" ;;
  *"field(name: \\"Status\\")"*) cat "\$s/status"; [[ ! -e \$s/status-fail ]] ;;
  *"--input -"*) echo "\$in" >"$tmp/mutation"; echo '{}' ;;
  *items*) echo '' ;;
  *) echo "unexpected gh \$*" >&2; exit 1 ;;
esac
EOF
chmod +x "$tmp/bin/gh"
export PATH="$tmp/bin:$PATH"

fail=0
has() { grep -qF -- "$1" <<<"$out" || { echo "FAIL missing: $1"; fail=1; }; }
lacks() { ! grep -qF -- "$1" <<<"$out" || { echo "FAIL unexpected: $1"; fail=1; }; }
writes() { grep -E 'label create|project create|project link|updateProjectV2Field|--input' "$tmp/calls" || true; }

opts() { jq -nc --args '{data: {node: {field: {id: "F", options: [$ARGS.positional[] | {id: ("o-" + .), name: ., color: "GRAY", description: ""}]}}}}' "$@"; }
all5=("To Refine" Todo "In Progress" "To Review" Done)

setup() { # bare repo, no docs, no board
  rm -rf "$tmp/state" "$tmp/calls" "$tmp/mutation" "$tmp/repo"; mkdir -p "$tmp/state" "$tmp/repo/src"
  cd "$tmp/repo"; git init -q; touch src/a.go; git add .
  echo "X-Oauth-Scopes: gist, repo" >"$tmp/state/auth"
  echo '[{"name":"bug"}]' >"$tmp/state/labels"
  echo '{"data":{"repository":{"projectsV2":{"nodes":[]}}}}' >"$tmp/state/linked"
  echo '{"projects":[{"number":3,"id":"P3","title":"Roadmap"}]}' >"$tmp/state/owner-projects"
  opts Todo "In Progress" Done >"$tmp/state/status"
}

# bare repo: every check fails, nothing is written
setup
out=$("$here/init.sh")
for c in steering architecture glossary scope project status labels; do has "fail $c"; done
lacks "pass s"; lacks "pass a"; lacks "pass g"; lacks "pass p"; lacks "pass l"
has "pass quick merge: suggest"
has "pass review: built-in"
has "manual workflows: Item added"
[[ -z $(writes) ]] || { echo "FAIL check wrote: $(writes)"; fail=1; }

# any one steering file passes check 1
for f in AGENTS.md CLAUDE.md llms.md .cursorrules .github/copilot-instructions.md; do
  setup; mkdir -p .github; echo "src/" >"$f"
  out=$("$here/init.sh"); has "pass steering: $f"
done

# quick merge: automatic when AGENTS.md or CLAUDE.md holds the exact setting line, CRLF or not
for f in AGENTS.md CLAUDE.md; do
  setup; printf 'src/ holds the code.\r\n\r\nflow quick merge: automatic\r\n' >"$f"  # CRLF too
  out=$("$here/init.sh"); has "pass quick merge: automatic"
done
setup; echo 'src/, and `flow quick merge: automatic`' >AGENTS.md
out=$("$here/init.sh"); has "pass quick merge: suggest"

# review: the command from AGENTS.md's setting line, else built-in
setup; printf 'src/\r\nflow review command: claude -p --model opus --tools ""\r\n' >AGENTS.md
out=$("$here/init.sh"); has 'pass review: claude -p --model opus --tools ""'
setup; echo 'src/, and `flow review command: omp -p`' >AGENTS.md; echo 'flow review command: omp -p' >CLAUDE.md
out=$("$here/init.sh"); has "pass review: built-in"

# #81: both settings from .flow.yml (CRLF, comments), which wins over the old lines
setup; printf '# flow\r\nquick_merge: automatic # trusted\r\nreview_command: omp -p\r\n' >.flow.yml
out=$("$here/init.sh"); has "pass quick merge: automatic"; has "pass review: omp -p"
setup; printf 'quick_merge: suggest\nreview_command: omp -p\n' >.flow.yml
printf 'flow quick merge: automatic\nflow review command: claude -p\n' >AGENTS.md
out=$("$here/init.sh"); has "pass quick merge: suggest"; has "pass review: omp -p"
setup; echo 'quick_merge: yes' >.flow.yml
out=$("$here/init.sh"); has "pass quick merge: suggest"; has "pass review: built-in"
setup; echo 'board: github' >.flow.yml; printf 'flow quick merge: automatic\nflow review command: claude -p\n' >AGENTS.md
out=$("$here/init.sh"); has "pass quick merge: automatic"; has "pass review: claude -p"

# architecture: ARCHITECTURE.md or docs/architecture*; glossary: GLOSSARY.md
setup; mkdir docs; echo src >docs/architecture-overview.md; echo src >GLOSSARY.md
out=$("$here/init.sh"); has "pass architecture: docs/architecture-overview.md"; has "pass glossary: GLOSSARY.md"

# staleness: a deleted path is flagged; a doc whose references exist is not
setup; mkdir scripts; touch scripts/run.sh; git add .
printf 'Run `scripts/run.sh` and `scripts/gone.sh`, see [x](src/a.go) and `src/old/` and `mattpocock/skills` and `SKILL.md`.\n' >CLAUDE.md
out=$("$here/init.sh")
has "fail stale CLAUDE.md: missing scripts/gone.sh, src/old"
lacks "scripts/run.sh,"; lacks "missing src/a.go"; lacks "mattpocock"; lacks "SKILL.md"
printf 'Run `scripts/run.sh` in src.\n' >CLAUDE.md
out=$("$here/init.sh"); has "pass stale CLAUDE.md"
# a top-level dir the doc never mentions
printf 'Run `scripts/run.sh`, my-src-tools.\n' >CLAUDE.md
out=$("$here/init.sh"); has "fail stale CLAUDE.md: undocumented src/"
# ...but not for a glossary or a file that only imports another; and Go symbols aren't paths
printf 'Run `scripts/run.sh` and `src/a.Func` in src.\n' >AGENTS.md; printf '@AGENTS.md\n' >CLAUDE.md; echo 'Term: a thing' >GLOSSARY.md
out=$("$here/init.sh"); has "pass stale AGENTS.md"; has "pass stale CLAUDE.md"; has "pass stale GLOSSARY.md"
# names match in any case
rm AGENTS.md CLAUDE.md; echo src >Claude.md; out=$("$here/init.sh"); has "pass steering: Claude.md"

# scope: passes with the project scope
setup; echo "X-Oauth-Scopes: project, repo" >"$tmp/state/auth"
out=$("$here/init.sh"); has "pass scope"

# projects lists the owner's; link writes the cache board.sh reads
setup
out=$("$here/init.sh" projects); has "3	P3	Roadmap"
"$here/init.sh" link 3 >/dev/null
grep -q "project link 3 --owner o --repo o/r" "$tmp/calls" || { echo "FAIL link not called"; fail=1; }
[[ $(<.git/andboson-flow/project) == P3 ]] || { echo "FAIL cache not written"; fail=1; }
opts "${all5[@]}" >"$tmp/state/status"
"$here/board.sh" >/dev/null || { echo "FAIL board.sh after link: exit $?"; fail=1; }

# create: new project named after the repo, linked, five Status options in order
setup
"$here/init.sh" create >/dev/null
grep -q "project create --owner o --title r" "$tmp/calls" || { echo "FAIL create not called"; fail=1; }
grep -q "project link 9 --owner o --repo o/r" "$tmp/calls" || { echo "FAIL new project not linked"; fail=1; }
[[ $(<.git/andboson-flow/project) == PNEW ]] || { echo "FAIL new project not cached"; fail=1; }
got=$(jq -c '[.variables.o[] | [.id // "-", .name]]' "$tmp/mutation")
want='[["-","To Refine"],["o-Todo","Todo"],["o-In Progress","In Progress"],["-","To Review"],["o-Done","Done"]]'
[[ $got == "$want" ]] || { echo "FAIL options: $got"; fail=1; }

# options keeps an existing project's extra columns, after the five
setup; mkdir -p .git/andboson-flow; echo P1 >.git/andboson-flow/project
opts Todo Backlog Done >"$tmp/state/status"
out=$("$here/init.sh"); has "fail status: missing To Refine, In Progress, To Review"
echo '{"errors":1}' >"$tmp/state/status"; echo 'exit 1' >"$tmp/state/status-fail"
out=$("$here/init.sh"); has "fail status: cannot read Project P1"; has "fail labels"; has "manual workflows"
rm "$tmp/state/status-fail"; opts Todo Backlog Done >"$tmp/state/status"
"$here/init.sh" options >/dev/null
got=$(jq -c '[.variables.o[].name]' "$tmp/mutation")
[[ $got == '["To Refine","Todo","In Progress","To Review","Done","Backlog"]' ]] || { echo "FAIL extra options: $got"; fail=1; }

# scope: read:project alone can't write the board
setup; echo "X-Oauth-Scopes: read:project, repo" >"$tmp/state/auth"
out=$("$here/init.sh"); has "fail scope"

# link: a Project already linked to the repo is cached without linking it again
setup; echo '{"data":{"repository":{"projectsV2":{"nodes":[{"id":"P3","number":3,"title":"Roadmap"}]}}}}' >"$tmp/state/linked"
"$here/init.sh" link 3 >/dev/null
! grep -q "project link" "$tmp/calls" || { echo "FAIL relinked an already-linked project"; fail=1; }
[[ $(<.git/andboson-flow/project) == P3 ]] || { echo "FAIL already-linked project not cached"; fail=1; }

# options: a Project with no Status field gets one, with the five columns
setup; mkdir -p .git/andboson-flow; echo P1 >.git/andboson-flow/project
echo '{"data":{"node":{"field":null}}}' >"$tmp/state/status"
"$here/init.sh" options >/dev/null
jq -e '(.query | contains("createProjectV2Field")) and .variables.p == "P1"' "$tmp/mutation" >/dev/null || { echo "FAIL Status field not created"; fail=1; }
got=$(jq -c '[.variables.o[].name]' "$tmp/mutation")
[[ $got == '["To Refine","Todo","In Progress","To Review","Done"]' ]] || { echo "FAIL new Status options: $got"; fail=1; }

# labels: missing ones created, existing ones left alone
setup; echo '[{"name":"wontfix"}]' >"$tmp/state/labels"
"$here/init.sh" labels >/dev/null
grep -q "label create needs-design" "$tmp/calls" || { echo "FAIL needs-design not created"; fail=1; }
grep -q "label create needs-info" "$tmp/calls" || { echo "FAIL needs-info not created"; fail=1; }
! grep -q "label create wontfix" "$tmp/calls" || { echo "FAIL existing label recreated"; fail=1; }

# fully set up: every check passes, nothing is written
setup
echo 'Code in `src/a.go`.' >AGENTS.md; echo 'Layout: src/' >ARCHITECTURE.md; echo 'src: code' >GLOSSARY.md
echo "X-Oauth-Scopes: project, repo" >"$tmp/state/auth"
echo '[{"name":"needs-design"},{"name":"needs-info"},{"name":"wontfix"}]' >"$tmp/state/labels"
echo '{"data":{"repository":{"projectsV2":{"nodes":[{"id":"P3","number":3,"title":"Roadmap"}]}}}}' >"$tmp/state/linked"
opts "${all5[@]}" >"$tmp/state/status"
out=$("$here/init.sh")
lacks "fail "
for c in steering architecture glossary "stale AGENTS.md" "stale ARCHITECTURE.md" "stale GLOSSARY.md" scope project status labels "quick merge: suggest"; do has "pass $c"; done
[[ -z $(writes) ]] || { echo "FAIL check wrote: $(writes)"; fail=1; }

((fail)) && exit 1
echo "all init tests passed"
