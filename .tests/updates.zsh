#!/usr/bin/env zsh
# Offline workflow test. Use real git refs, locks and timeout, and no real services.
emulate -LR zsh
setopt errexit nounset pipefail
root=${0:A:h:h}
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
export HOME="$scratch/home with spaces" XDG_STATE_HOME="$scratch/state"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$HOME/.gitconfig" GIT_ALLOW_PROTOCOL=file
export TMUX=test TRACE="$scratch/calls"
unset GIT_SSH_COMMAND GIT_SSH GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE SYSTEM_UPDATE_DAYS
state="$XDG_STATE_HOME/coderabbit-dotfiles"
mkdir -p "$HOME/sw/bin" "$HOME/.local/share/chezmoi"
cd "$HOME"
cp "$root/sw/bin/executable_autoupdate.zsh" sw/bin/autoupdate.zsh
cp "$root/sw/bin/executable_sync_brews.sh" sw/bin/sync_brews.sh
chmod +x sw/bin/autoupdate.zsh
cat > sw/bin/stub <<'SH'
#!/bin/sh
set -eu
tool=${0##*/}
echo "$tool $*" >> "$TRACE"
test "$GIT_TERMINAL_PROMPT:$GH_PROMPT_DISABLED:$GH_PAGER:$PAGER" = 0:1:cat:cat
if read -r input; then echo "unexpected stdin" >&2; exit 97; fi
case "$tool $*" in
  "chezmoi source-path") echo "$HOME/.local/share/chezmoi" ;;
  "chezmoi --force update") echo 'verbose output'; exit "${APPLY_RC:-0}" ;;
  "brew update") touch "$HOME/trust-available" ;;
  "brew trust "*) test -f "$HOME/trust-available"; exit "${TRUST_RC:-0}" ;;
  "brew tap") printf '%s\n' anomalyco/tap unrelated/tap hashicorp/tap ;;
  "brew upgrade") exit "${UPGRADE_RC:-0}" ;;
  "brew "*) test "$HOMEBREW_NO_ASK" = 1 ;;
  "gh api "*) echo v1 ;;
  "tmux source-file "*|"tldr --update"|"hook local") ;;
  *) exit 98 ;;
esac
SH
chmod +x sw/bin/stub
for name in chezmoi brew gh tldr tmux hook; do ln -s stub "sw/bin/$name"; done
export PATH="$HOME/sw/bin:$PATH"
rehash
print 'hook local' > .autoupdate_local.zsh
git init -q .local/share/chezmoi
git -C .local/share/chezmoi remote add origin https://github.com/other/dotfiles
git init -q upstream
git -C upstream -c user.email=test@example.org -c user.name=Fixture commit -qm first --allow-empty
git -C upstream tag v1
git config --global url."file://$HOME/upstream".insteadOf https://github.com/zdharma-continuum/zinit.git
git config --global --add url."file://$HOME/upstream".insteadOf https://github.com/jeffreytse/zsh-vi-mode.git
autoupdate.zsh --auto
[[ ! -e "$state/last-autoupdate" && $(wc -l < "$TRACE") -eq 1 ]]
git -C .local/share/chezmoi remote set-url origin git@github.com:coderabbitai/dotfiles.git
: > "$TRACE"
autoupdate.zsh --auto
[[ -s "$state/last-autoupdate" && ! -e "$state/last-attempt" ]]
[[ -s "$state/zinit" && -s "$state/zsh-vi-mode" ]]
grep -q 'Update complete' "$state/autoupdate.log"
grep -q 'holding .*14 more' "$state/autoupdate.log"
grep -q '^brew trust --tap anomalyco/tap$' "$TRACE"
grep -q '^brew trust --formula hashicorp/tap/terraform$' "$TRACE"
if grep -q 'unrelated' "$TRACE"; then exit 1; fi
grep -q '^tmux source-file ' "$TRACE"
diff -u <(printf '%s\n' chezmoi chezmoi hook brew brew brew brew brew brew gh gh tldr tmux) <(cut -d' ' -f1 "$TRACE")
: > "$TRACE"
print $(( $(date +%s) - 8*86400 )) > "$state/last-autoupdate"
SYSTEM_UPDATE_DAYS=14 autoupdate.zsh --auto
[[ ! -s "$TRACE" ]]
print 'schedule, origin, cooldown and stage order passed'
# The picker can be run immediately and must not consume the dismissal key.
output=$(autoupdate.zsh --force <<< 'key')
[[ "$output" == *'Update complete.' && "$output" != *'verbose output'* ]]
grep -q 'verbose output' "$state/autoupdate.log"
[[ -s "$state/autoupdate.log.previous" ]]
: > "$TRACE"
if APPLY_RC=9 autoupdate.zsh --force >out 2>&1; then exit 1; fi
grep -q 'exit 9' out
[[ $(wc -l < "$TRACE") -eq 1 ]]
if UPGRADE_RC=7 autoupdate.zsh --auto; then exit 1; fi
grep -q 'Homebrew packages failed' "$state/autoupdate.log"
grep -q '^tmux source-file ' "$TRACE"
[[ -s "$state/last-attempt" ]]
: > "$TRACE"
autoupdate.zsh --auto
[[ ! -s "$TRACE" ]]
if TRUST_RC=1 autoupdate.zsh --force >out 2>&1; then exit 1; fi
grep -q "^brew trust " "$TRACE"
if grep -q '^brew upgrade' "$TRACE"; then exit 1; fi
print 'manual run, log rotation, failure isolation and backoff passed'
# A moved tag must wait all over again, even after 14 days.
read -r old since < "$state/zinit"
print "$old 1" > "$state/zinit"
git -C upstream -c user.email=test@example.org -c user.name=Fixture commit -qm second --allow-empty
git -C upstream tag -f v1 >/dev/null
autoupdate.zsh --zinit >out 2>&1
grep -q 'holding .*14 more' out
read -r new since < "$state/zinit"
[[ "$old" != "$new" ]]
print "$new 1" > "$state/zinit"
autoupdate.zsh --zinit >out 2>&1
[[ $(git -C .local/share/zinit/zinit.git rev-parse refs/coderabbit/installed-stable) == "$new" ]]
print "$old 1" > "$state/zinit"
autoupdate.zsh --zinit >out 2>&1
[[ ! -e "$state/zinit" ]]
print 'moved and withdrawn tags and stable installation passed'
# A second updater must leave the first run and its log alone.
(
  zmodload zsh/system
  zsystem flock -t 0 "$state/workflow.lock"
  : > "$TRACE"
  autoupdate.zsh --auto
  if autoupdate.zsh --force >out 2>&1; then exit 1; fi
  grep -q 'already running' out
  [[ ! -s "$TRACE" ]]
)
print 'concurrent update rejection passed'
# Shorten the local hook deadline for a real blocked process.
sed "s/ 300 zsh/ 1 zsh/" sw/bin/autoupdate.zsh > short.zsh
print 'sleep 20' > .autoupdate_local.zsh
: > "$TRACE"
if zsh -f short.zsh --force >out 2>&1; then exit 1; fi
grep -q 'Running local updates timed out' out
grep -q '^tmux source-file ' "$TRACE"
print 'timeout and continuation passed'
