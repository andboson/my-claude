#!/usr/bin/env bash
# shellcheck shell=bash
# Sourced by review.sh, quick-merge.sh and init.sh: reads a flow setting from the
# repo's .flow.yml, falling back to the old prose lines in AGENTS.md / CLAUDE.md.
# Not in lib.sh: that one calls gh and makes the cache dir when sourced.
#   base_setting REF KEY    the setting as committed at git REF (the PR's head, or HEAD)
#   tree_setting ROOT KEY   the setting as in the files under ROOT
# KEY is quick_merge, review_command or review_timeout; prints the value, or nothing when unset.
# .flow.yml is flat `key: value`: `#` comments, CRLF and blank lines are fine, the
# first occurrence of a key wins, and the file wins over an old line.
# ponytail: values are plain scalars, so no quote handling, and ` #` always starts a
# comment, so a command can't contain it. #88 removes the old-line fallback once
# init has moved repos to .flow.yml.

# the value of KEY in the .flow.yml on stdin
yml_value() {
  tr -d '\r' | sed -E '1s/^\xEF\xBB\xBF//' | sed -nE "/^$1:/{s/^$1:[[:space:]]*//; s/(^|[[:space:]]+)#.*\$//; s/[[:space:]]+\$//; s/^(\"(.*)\"|'(.*)')\$/\2\3/; p; q}"
}
# the command of the old "flow review command: <command>" line on stdin
old_review_command() {
  tr -d '\r' | sed -n 's/^flow review command:[[:space:]]*//p' | sed -n '1s/[[:space:]]*$//p'
}
# setting_from KEY YML AGENTS CLAUDE: the texts of the three files; empty when a file is absent
setting_from() {
  local v; v=$(yml_value "$1" <<<"$2")
  # a key set to nothing still counts as set: it switches the old line off
  if [[ -z $v ]] && ! tr -d '\r' <<<"$2" | sed '1s/^\xEF\xBB\xBF//' | grep -q "^$1:"; then
    case $1 in
      quick_merge) if grep -qxF 'flow quick merge: automatic' < <(tr -d '\r' <<<"$3"$'\n'"$4"); then v=automatic; fi ;;
      review_command) v=$(old_review_command <<<"$3") ;;  # AGENTS.md only, as before
    esac
  fi
  if [[ $1 == quick_merge && $v != automatic ]]; then v=; fi  # anything else is suggest
  printf '%s' "$v"
}
# a file at a git ref; --follow-symlinks: AGENTS.md may link to CLAUDE.md; tail drops the
# "blob" or "missing" header
git_blob() { git cat-file --batch --follow-symlinks <<<"$1:$2" | tail -n +2; }
base_setting() {
  setting_from "$2" "$(git_blob "$1" .flow.yml)" "$(git_blob "$1" AGENTS.md)" "$(git_blob "$1" CLAUDE.md)"
}
tree_setting() {
  setting_from "$2" "$(cat "$1/.flow.yml" 2>/dev/null || true)" "$(cat "$1/AGENTS.md" 2>/dev/null || true)" \
    "$(cat "$1/CLAUDE.md" 2>/dev/null || true)"
}
