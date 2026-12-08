#!/usr/bin/env bash
# The git worktrees pickup builds in: .claude/worktrees/flow-N under the main checkout,
# which keeps them inside the session's folders. See docs/adr/0004.
# Usage: worktree.sh add N [branch]  prints the path: N's worktree if it has one, else a new one
#                                    on the branch, or detached at origin's default branch
#        worktree.sh remove N        removes it; refuses one with uncommitted files or with
#                                    commits on no branch
#        worktree.sh sweep [N...]    removes every one remove would, and each listed (done) N
#                                    even if dirty; prints "removed N" or "dirty N <path>" and its files
set -euo pipefail
usage() { echo "usage: worktree.sh add N [branch] | remove N | sweep [N...]" >&2; exit 2; }
main=$(git worktree list --porcelain | sed -n '1s/^worktree //p')
base=$main/.claude/worktrees
# a leftover directory without its own .git resolves to the main checkout
is_tree() { [[ $(git -C "$1" rev-parse --show-toplevel 2>/dev/null) -ef $1 ]]; }
# removes $1 unless it holds work: uncommitted files, or commits on no branch
drop() {
  is_tree "$1" || { rmdir "$1"; return; }  # rmdir: only an empty leftover
  [[ -n $(git -C "$1" for-each-ref --count=1 --contains HEAD) ]] &&
    git -c status.showUntrackedFiles=normal worktree remove "$1"
}

case ${1:-} in
  add)
    (($# == 2 || $# == 3)) || usage
    path=$base/flow-$2
    git worktree prune
    [[ ! -d $path ]] || is_tree "$path" || rmdir "$path" 2>/dev/null ||
      { echo "worktree.sh: $path has files but is not a worktree" >&2; exit 1; }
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
    [[ ! -d $base/flow-$2 ]] || drop "$base/flow-$2" ||
      { echo "worktree.sh: kept $base/flow-$2" >&2; exit 1; } ;;
  sweep)
    shift
    git worktree prune
    # ponytail: assumes one pickup loop per clone, so a clean tree is unused;
    # `git worktree lock` while an agent works in one would lift that.
    for path in "$base"/flow-*; do
      [[ -d $path ]] || continue
      n=${path##*/flow-}
      # a failure keeps that one and moves on
      if [[ " $* " != *" $n "* ]]; then drop "$path" 2>/dev/null || true
      elif is_tree "$path"; then git worktree remove --force "$path" || true
      else rm -rf "$path" || true
      fi
      if [[ ! -e $path ]]; then echo "removed $n"
      else
        echo "dirty $n $path"
        ! is_tree "$path" || git -C "$path" status --porcelain || true
      fi
    done ;;
  *) usage ;;
esac
