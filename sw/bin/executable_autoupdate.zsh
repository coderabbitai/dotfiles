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

# Never borrow the picker terminal for a pager, credentials or a local hook.
exec </dev/null
export GIT_TERMINAL_PROMPT=0 GH_PROMPT_DISABLED=1 GIT_PAGER=cat GH_PAGER=cat PAGER=cat
export SSH_ASKPASS_REQUIRE=never
if [[ -z ${GIT_SSH_COMMAND-} && -z ${GIT_SSH-} ]]; then
  export GIT_SSH_COMMAND='ssh -o BatchMode=yes -o ConnectTimeout=15'
fi

# macOS ships timeout on newer systems. Homebrew coreutils provides gtimeout.
deadline=${commands[gtimeout]:-${commands[timeout]}}
if [[ -z "$deadline" ]]; then
  print -u2 'Updates require timeout or gtimeout (coreutils).'
  exit 1
fi

recent_run() {
  local stamp
  [[ -r "$1" ]] && read -r stamp < "$1" && [[ "$stamp" == <-> ]] &&
    (( stamp <= now && now - stamp < $2 ))
}

run_step() {
  local label=$1 limit=$2 rc
  shift 2
  [[ "$mode" == --auto ]] || print -r -- "$label..."
  print -r -- "[$(date)] $label" >> "$log" || return 1
  "$deadline" -k 10 "$limit" "$@" >> "$log" 2>&1 && return 0
  rc=$?
  if (( rc == 124 || rc == 137 )); then
    print -u2 -- "$label timed out after ${limit}s. See $log"
  else
    print -u2 -- "$label failed (exit $rc). See $log"
  fi
  return 1
}

if [[ "$1" == --force || "$1" == --auto ]]; then
  touch -- "$state_dir/workflow.lock" || exit 1
  zsystem flock -t 0 "$state_dir/workflow.lock" 2>/dev/null || {
    [[ "$1" == --auto ]] && exit 0
    print -u2 'The update is already running.'
    exit 1
  }

  mode=$1
  log="$state_dir/autoupdate.log"
  last="$state_dir/last-autoupdate"
  attempt="$state_dir/last-attempt"
  if [[ "$1" == --auto ]]; then
    now=$(date +%s) || exit 1
    update_days="${SYSTEM_UPDATE_DAYS:-7}"
    [[ "$update_days" == <-> ]] || update_days=7
    recent_run "$last" "$((update_days * 86400))" && exit 0
    recent_run "$attempt" 3600 && exit 0

    if ! checkout=$("$deadline" -k 5 15 chezmoi source-path) || [[ -z "$checkout" ]] ||
       ! upstream=$("$deadline" -k 5 15 git -C "$checkout" remote get-url origin); then
      print -r -- "$now" > "$attempt"
      print -r -- "[$(date)] Could not verify the Chezmoi source or its Git origin." >> "$log"
      exit 1
    fi
    case "${upstream%.git}" in
      https://github.com/coderabbitai/dotfiles|git@github.com:coderabbitai/dotfiles|ssh://git@github.com/coderabbitai/dotfiles) ;;
      *) exit 0 ;;
    esac
    # Back off after an interrupted run without losing the whole update interval.
    print -r -- "$now" > "$attempt" || exit 1
  fi

  if [[ -f "$log" ]]; then
    mv -f -- "$log" "$log.previous" || exit 1
  fi
  # Keep this run's diagnostics even when launched in the background.
  if [[ "$mode" == --auto ]]; then
    exec >> "$log" 2>&1
  fi
  run_step 'Updating managed dotfiles' 180 chezmoi --force update || exit 1
  result=0
  if [[ -f "$HOME/.autoupdate_local.zsh" ]]; then
    run_step 'Running local updates' 300 zsh -f "$HOME/.autoupdate_local.zsh" || result=1
  fi
  run_step 'Updating Homebrew packages' 1800 zsh -f "$HOME/sw/bin/sync_brews.sh" --upgrade-only || result=1
  run_step 'Checking Zinit' 120 zsh -f "${0:A}" --zinit || result=1
  run_step 'Checking zsh-vi-mode' 120 zsh -f "${0:A}" --vi-mode || result=1
  if (( $+commands[tldr] )); then
    run_step 'Refreshing tldr' 60 tldr --update || result=1
  fi
  if [[ -n "$TMUX" ]]; then
    run_step 'Reloading tmux' 30 tmux source-file "$HOME/.tmux.conf" || result=1
  fi
  (( result == 0 )) || exit 1
  if [[ "$1" == --auto ]]; then
    date +%s > "$last" || exit 1
    rm -f -- "$attempt"
  fi
  print 'Update complete.'
  exit 0
fi

touch -- "$state_dir/lock" || exit 1
zsystem flock -t 0 "$state_dir/lock" 2>/dev/null || {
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
tag=$("$deadline" -k 5 30 gh api "repos/$upstream/releases/latest" \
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

"$deadline" -k 5 60 git -C "$checkout" fetch --no-tags "https://github.com/$upstream.git" \
  "+refs/tags/${tag}:refs/coderabbit/stable-candidate" || exit 1
candidate=$(git -C "$checkout" rev-parse --verify 'refs/coderabbit/stable-candidate^{commit}') || exit 1
installed=$(git -C "$checkout" rev-parse --verify HEAD 2>/dev/null)
managed_ref=refs/coderabbit/installed-stable
managed=$(git -C "$checkout" rev-parse --verify "$managed_ref" 2>/dev/null)
if [[ "$candidate" == "$installed" && "$candidate" == "$managed" ]]; then
  # A withdrawn candidate must restart its cooldown if it returns later.
  rm -f -- "$state_dir/$component" || exit 1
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
