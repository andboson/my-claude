#!/usr/bin/env bash
# The git worktrees pickup builds in: .claude/worktrees/flow-N under the main checkout,
# which keeps them inside the session's folders. See docs/adr/0004.
# Usage: worktree.sh add N [branch]  prints the path: N's worktree if it has one, else a new one
#                                    on the branch, or detached at origin's default branch
#        worktree.sh remove N        removes it; refuses one with uncommitted files
#        worktree.sh sweep [N...]    removes every clean one, and each listed (done) N even if
#                                    dirty; prints "removed N" or "dirty N <path>" and its files
set -euo pipefail
usage() { echo "usage: worktree.sh add N [branch] | remove N | sweep [N...]" >&2; exit 2; }
main=$(git worktree list --porcelain | sed -n '1s/^worktree //p')
base=$main/.claude/worktrees

case ${1:-} in
  add)
    (($# == 2 || $# == 3)) || usage
    path=$base/flow-$2
    git worktree prune
    if [[ ! -d $path ]]; then
      # ignored through info/exclude, so nothing is committed to the repo
      git -C "$main" check-ignore -q .claude/worktrees/x || {
        exclude=$(git rev-parse --path-format=absolute --git-common-dir)/info/exclude
        mkdir -p "${exclude%/*}"
        printf '\n/.claude/worktrees/\n' >>"$exclude"
      }
      git fetch -q origin
      if [[ -n ${3:-} ]]; then git worktree add -q "$path" "$3" >&2
      else
        def=$(git ls-remote --symref origin HEAD | awk '$1 == "ref:" { sub("refs/heads/", "", $2); print $2 }')
        git worktree add -q --detach "$path" "origin/$def" >&2
      fi
    fi
    echo "$path" ;;
  remove)
    (($# == 2)) || usage
    git worktree prune
    [[ ! -d $base/flow-$2 ]] || git worktree remove "$base/flow-$2" ;;
  sweep)
    shift
    git worktree prune
    for path in "$base"/flow-*; do
      [[ -d $path ]] || continue
      n=${path##*/flow-}
      if [[ " $* " == *" $n "* ]]; then git worktree remove --force "$path"; echo "removed $n"
      elif git worktree remove "$path" 2>/dev/null; then echo "removed $n"
      else echo "dirty $n $path"; git -C "$path" status --porcelain
      fi
    done ;;
  *) usage ;;
esac
