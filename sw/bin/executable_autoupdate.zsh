#!/usr/bin/env zsh

# Keep the legacy flag for the tmux shortcut.
case "${1-}:$#" in
  --force:1|--auto:1|--zinit:1|--vi-mode:1) ;;
  *)
    print -u2 'Usage: autoupdate.zsh --force | --auto | --zinit | --vi-mode'
    exit 2 ;;
esac

state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/coderabbit-dotfiles"
umask 077
mkdir -p -- "$state_dir" || exit 1
zmodload zsh/system || exit 1

if [[ "$1" == --force || "$1" == --auto ]]; then
  touch -- "$state_dir/workflow.lock" || exit 1
  zsystem flock -t 0 "$state_dir/workflow.lock" || {
    [[ "$1" == --auto ]] && exit 0
    print -u2 'The update is already running.'
    exit 1
  }

  if [[ "$1" == --auto ]]; then
    now=$(date +%s) || exit 1
    last_update=0
    if [[ -r "$state_dir/last-autoupdate" ]]; then
      read -r last_update < "$state_dir/last-autoupdate"
      [[ "$last_update" == <-> ]] || last_update=0
    fi
    update_days="${SYSTEM_UPDATE_DAYS:-7}"
    [[ "$update_days" == <-> ]] || update_days=7
    (( now - last_update >= update_days * 86400 )) || exit 0

    checkout=$(chezmoi source-path) || exit 1
    upstream=$(git -C "$checkout" remote get-url origin) || exit 1
    case "${upstream%.git}" in
      https://github.com/coderabbitai/dotfiles|git@github.com:coderabbitai/dotfiles|ssh://git@github.com/coderabbitai/dotfiles) ;;
      *) exit 0 ;;
    esac
    print -r -- "$now" > "$state_dir/last-autoupdate" || exit 1
    exec >> "$state_dir/autoupdate.log" 2>&1
  fi

  print 'Updating managed dotfiles...'
  GIT_TERMINAL_PROMPT=0 chezmoi --force update || exit 1
  result=0

  if [[ -f "$HOME/.autoupdate_local.zsh" ]]; then
    print 'Running local updates...'
    zsh -f "$HOME/.autoupdate_local.zsh" || result=1
  fi

  print 'Updating Homebrew packages...'
  zsh -f "$HOME/sw/bin/sync_brews.sh" --upgrade-only || result=1

  print 'Checking stable shell releases...'
  for component_flag in --zinit --vi-mode; do
    zsh -f "${0:A}" "$component_flag" || result=1
  done

  if command -v tldr >/dev/null 2>&1; then
    tldr --update || result=1
  fi

  if [[ -n "$TMUX" ]]; then
    tmux source-file "$HOME/.tmux.conf" || result=1
  fi
  if (( result == 0 )); then
    print 'Update complete.'
  fi
  exit "$result"
fi

touch -- "$state_dir/lock" || exit 1
zsystem flock -t 0 "$state_dir/lock" || {
  print -u2 'Another dotfiles update is running.'
  exit 1
}

# Use local observation time. A new or moved ref starts a fresh cooldown.
cooldown_elapsed() {
  local target="$1" commit="$2" receipt="$state_dir/$1" observed since now remaining
  local cooldown_seconds=$((14 * 24 * 60 * 60))
  now=$(date +%s) || return 2
  if [[ -f "$receipt" ]]; then
    read -r observed since < "$receipt"
  fi
  if [[ "$observed" != "$commit" || "$since" != <-> ]] || (( since > now )); then
    print -r -- "$commit $now" > "$receipt" || return 2
    since=$now
  fi
  remaining=$((cooldown_seconds - (now - since)))
  if (( remaining > 0 )); then
    print -r -- "$target: holding $commit for $(((remaining + 86399) / 86400)) more day(s)."
    return 1
  fi
}

case "$1" in
  --zinit)
    component=zinit
    upstream=zdharma-continuum/zinit
    checkout="$HOME/.local/share/zinit/zinit.git"
    ;;
  --vi-mode)
    component=zsh-vi-mode
    upstream=jeffreytse/zsh-vi-mode
    checkout="$state_dir/zsh-vi-mode.git"
    ;;
esac

# The latest release endpoint excludes drafts and prereleases.
tag=$(gh api "repos/$upstream/releases/latest" \
  --jq 'select(.draft == false and .prerelease == false and .published_at != null) | .tag_name') || exit 1
[[ -n "$tag" ]] && git check-ref-format "refs/tags/$tag" || {
  print -u2 -- "No published stable release found for $component."
  exit 1
}

if [[ ! -d "$checkout/.git" ]]; then
  [[ ! -e "$checkout" ]] || { print -u2 -- "$checkout exists without a Git checkout."; exit 1; }
  git init -q "$checkout" || exit 1
fi
changes=$(git -C "$checkout" status --porcelain) || exit 1
[[ -z "$changes" ]] || { print -u2 -- "$component checkout has local changes."; exit 1; }

git -C "$checkout" fetch --no-tags "https://github.com/$upstream.git" \
  "+refs/tags/${tag}:refs/coderabbit/stable-candidate" || exit 1
candidate=$(git -C "$checkout" rev-parse --verify 'refs/coderabbit/stable-candidate^{commit}') || exit 1
installed=$(git -C "$checkout" rev-parse --verify HEAD 2>/dev/null)
managed_ref=refs/coderabbit/installed-stable
managed=$(git -C "$checkout" rev-parse --verify "$managed_ref" 2>/dev/null)
if [[ "$candidate" == "$installed" && "$candidate" == "$managed" ]]; then
  print -r -- "$component is already on $tag."
  exit 0
fi
if [[ -n "$installed" ]] && ! git -C "$checkout" merge-base --is-ancestor "$installed" "$candidate"; then
  # On the first managed update, an existing development checkout may be ahead of stable.
  if [[ -n "$managed" ]] || ! git -C "$checkout" merge-base --is-ancestor "$candidate" "$installed"; then
    print -u2 -- "The latest stable $component release does not advance the installed commit."
    exit 1
  fi
fi
cooldown_elapsed "$component" "$candidate"
case $? in 1) exit 0 ;; 2) exit 1 ;; esac
git -C "$checkout" switch --detach "$candidate" || exit 1
git -C "$checkout" update-ref "$managed_ref" "$candidate" || exit 1
rm -f -- "$state_dir/$component"
print -r -- "Installed $component $tag ($candidate)."
