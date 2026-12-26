#!/usr/bin/env bash

if [[ $# != 2 || ! "$1" =~ ^[a-zA-Z0-9][a-zA-Z0-9-]*$ ]]; then
  printf 'Usage: %s <GitHub organization> <base directory>\n' "${0##*/}" >&2
  exit 1
fi

org=$1
destination="$2/$org"
if [[ -L "$destination" ]]; then
  printf 'Skipping symlink: %s\n' "$destination" >&2
  exit 1
fi
mkdir -p -- "$destination" || exit 1

export GIT_TERMINAL_PROMPT=0
export SSH_ASKPASS_REQUIRE=never
if [[ -z "${GIT_SSH_COMMAND:-}" && -z "${GIT_SSH:-}" ]]; then
  export GIT_SSH_COMMAND='ssh -o BatchMode=yes -o ConnectTimeout=15'
fi
# Honor the transport selected during GitHub CLI setup.
if [[ "$(GH_PROMPT_DISABLED=1 gh config get git_protocol --host github.com 2>/dev/null)" == ssh ]]; then
  github_origin=ssh://git@github.com
else
  github_origin=https://github.com
fi
repos=$(GH_PROMPT_DISABLED=1 gh repo list "$org" --limit 99999 --json name --jq '.[].name') || exit 1
failed=0
while IFS= read -r name; do
  [[ -n "$name" ]] || continue
  if [[ ! "$name" =~ ^[a-zA-Z0-9_.-]+$ || "$name" == . || "$name" == .. ]]; then
    printf 'Skipping invalid repository name: %s\n' "$name" >&2
    failed=1
    continue
  fi
  target="$destination/$name"
  [[ ! -e "$target" && ! -L "$target" ]] || continue
  if git -c core.hooksPath=/dev/null clone --quiet -- "$github_origin/$org/$name.git" "$target"; then
    printf '%s: cloned\n' "$name"
  else
    printf '%s: clone failed\n' "$name" >&2
    failed=1
  fi
done <<< "$repos"
exit "$failed"
