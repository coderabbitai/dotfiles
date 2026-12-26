#!/usr/bin/env zsh

# Keep the legacy command name and flag for existing shortcuts.
if [[ "$#" -ne 1 || "$1" != '--force' ]]; then
  print -u2 'Usage: autoupdate.zsh --force (updates managed dotfiles only)'
  exit 2
fi

exec chezmoi update -v
