#!/usr/bin/env bash

if [[ $# != 1 || ! -d "$1" ]]; then
  printf 'Usage: %s <directory containing Git repositories>\n' "${0##*/}" >&2
  exit 1
fi

export GIT_TERMINAL_PROMPT=0
export GIT_EDITOR=false
export SSH_ASKPASS_REQUIRE=never
if [[ -z "${GIT_SSH_COMMAND:-}" && -z "${GIT_SSH:-}" ]]; then
  export GIT_SSH_COMMAND='ssh -o BatchMode=yes -o ConnectTimeout=15'
fi

# Skip linked worktrees and symlinks. Never search for a repo in a parent directory.
shopt -s nullglob
failed=0
for repo in "$1"/*; do
  [[ ! -L "$repo" && -d "$repo/.git" ]] || continue
  name=${repo##*/}
  # Work on the default branch tracking origin. Existing feature-branch workflows stay local.
  branch=$(git -C "$repo" symbolic-ref --quiet HEAD) || {
    printf '%s: skipped (detached HEAD)\n' "$name"
    continue
  }
  default=$(git -C "$repo" symbolic-ref --quiet refs/remotes/origin/HEAD) || {
    printf '%s: skipped (origin default branch is unknown)\n' "$name"
    continue
  }
  upstream=$(git -C "$repo" rev-parse --symbolic-full-name '@{upstream}' 2>/dev/null) || upstream=
  if [[ "$upstream" != "$default" || "$branch" != "refs/heads/${default#refs/remotes/origin/}" ]]; then
    printf '%s: skipped (not on the default tracking branch)\n' "$name"
    continue
  fi

  in_progress=false
  for marker in rebase-merge rebase-apply MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD sequencer BISECT_START; do
    if [[ -e "$repo/.git/$marker" ]]; then
      in_progress=true
      break
    fi
  done
  if $in_progress; then
    printf '%s: skipped (Git operation in progress)\n' "$name"
    continue
  fi

  if ! changes=$(git -C "$repo" --no-optional-locks status --porcelain); then
    printf '%s: could not read working tree status\n' "$name" >&2
    failed=1
    continue
  fi
  if [[ -n "$changes" ]]; then
    printf '%s: skipped (local changes)\n' "$name"
    continue
  fi

  if ! git -C "$repo" -c core.hooksPath=/dev/null fetch --quiet --no-recurse-submodules origin; then
    printf '%s: fetch failed\n' "$name" >&2
    failed=1
    continue
  fi
  if [[ "$(git -C "$repo" rev-parse HEAD)" == "$(git -C "$repo" rev-parse "$default")" ]]; then
    continue
  fi
  if ! git -C "$repo" merge-base --is-ancestor HEAD "$default"; then
    printf '%s: skipped (local commits or divergent history)\n' "$name"
    continue
  fi
  if [[ "$(git -C "$repo" symbolic-ref --quiet HEAD)" != "$branch" ]] ||
     ! changes=$(git -C "$repo" --no-optional-locks status --porcelain) || [[ -n "$changes" ]]; then
    printf '%s: skipped (checkout changed during fetch)\n' "$name"
    continue
  fi
  if git -C "$repo" -c core.hooksPath=/dev/null -c submodule.recurse=false merge --quiet --ff-only --no-autostash "$default"; then
    printf '%s: updated\n' "$name"
  else
    printf '%s: fast-forward failed\n' "$name" >&2
    failed=1
  fi
done
exit "$failed"
