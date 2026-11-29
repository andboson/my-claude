# shellcheck shell=bash disable=SC2034
# Shared by the flow scripts: the repo and this clone's cache dir.
repo=$(gh repo view --json nameWithOwner -q .nameWithOwner)
dir="$(git rev-parse --path-format=absolute --git-common-dir)/andboson-flow"
mkdir -p "$dir"
