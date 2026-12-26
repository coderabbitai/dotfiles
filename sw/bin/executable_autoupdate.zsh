#!/usr/bin/env zsh

# Keep the legacy flag for the tmux shortcut.
case "${1-}:$#" in
  --force:1|--zinit:1) ;;
  *)
    print -u2 'Usage: autoupdate.zsh --force (dotfiles) or --zinit (Zinit stable release)'
    exit 2 ;;
esac

state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/coderabbit-dotfiles"
umask 077
mkdir -p -- "$state_dir" || exit 1
touch -- "$state_dir/lock" || exit 1
zmodload zsh/system || exit 1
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

if [[ "$1" == --force ]]; then
  checkout=$(chezmoi source-path) || exit 1
  [[ "$(git -C "$checkout" symbolic-ref --quiet --short HEAD)" == master ]] || {
    print -u2 'Dotfiles updates require the master branch in the Chezmoi source checkout.'
    exit 1
  }
  changes=$(git -C "$checkout" status --porcelain) || exit 1
  [[ -z "$changes" ]] || { print -u2 'Chezmoi source checkout has local changes.'; exit 1; }
  git -C "$checkout" fetch --no-tags origin refs/heads/master:refs/remotes/origin/master || exit 1
  candidate=$(git -C "$checkout" rev-parse --verify refs/remotes/origin/master) || exit 1
  installed=$(git -C "$checkout" rev-parse HEAD) || exit 1
  if [[ "$candidate" == "$installed" && ! -f "$state_dir/dotfiles" ]]; then
    print 'Managed dotfiles are current.'
    exit 0
  fi
  git -C "$checkout" merge-base --is-ancestor "$installed" "$candidate" || exit 1
  cooldown_elapsed dotfiles "$candidate"
  case $? in 1) exit 0 ;; 2) exit 1 ;; esac
  git -C "$checkout" merge --ff-only "$candidate" || exit 1
  chezmoi apply -v || exit 1
  rm -f -- "$state_dir/dotfiles"
  exit $?
fi

# GitHub's latest release endpoint selects the upstream stable release.
tag=$(gh api repos/zdharma-continuum/zinit/releases/latest \
  --jq 'select(.draft == false and .prerelease == false and .published_at != null) | .tag_name') || exit 1
[[ -n "$tag" ]] && git check-ref-format "refs/tags/$tag" || {
  print -u2 'No published stable Zinit release found.'
  exit 1
}

checkout="$HOME/.local/share/zinit/zinit.git"
if [[ ! -d "$checkout/.git" ]]; then
  [[ ! -e "$checkout" ]] || { print -u2 'Zinit path exists without a Git checkout.'; exit 1; }
  git init -q "$checkout" || exit 1
fi
changes=$(git -C "$checkout" status --porcelain) || exit 1
[[ -z "$changes" ]] || { print -u2 'Zinit checkout has local changes.'; exit 1; }
git -C "$checkout" fetch --no-tags https://github.com/zdharma-continuum/zinit.git \
  "+refs/tags/${tag}:refs/coderabbit/stable-zinit" || exit 1
candidate=$(git -C "$checkout" rev-parse --verify 'refs/coderabbit/stable-zinit^{commit}') || exit 1
installed=$(git -C "$checkout" rev-parse --verify HEAD 2>/dev/null)
if [[ "$candidate" == "$installed" ]]; then
  print -r -- "Zinit is already on $tag."
  rm -f -- "$state_dir/zinit"
  exit $?
fi
if [[ -n "$installed" ]] && ! git -C "$checkout" merge-base --is-ancestor "$installed" "$candidate"; then
  print -u2 'The stable Zinit release is not ahead of the installed commit. Leaving it in place.'
  exit 1
fi
cooldown_elapsed zinit "$candidate"
case $? in 1) exit 0 ;; 2) exit 1 ;; esac
git -C "$checkout" switch --detach "$candidate" || exit 1
rm -f -- "$state_dir/zinit"
