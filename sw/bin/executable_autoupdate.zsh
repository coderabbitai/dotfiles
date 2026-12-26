#!/usr/bin/env zsh

# Keep the legacy command name and flag for existing shortcuts.
if [[ "$#" -ne 1 || "$1" != '--force' ]]; then
  print -u2 'Usage: autoupdate.zsh --force (pulls dotfiles for review)'
  exit 2
fi

chezmoi update --apply=false || exit $?
print 'Review the changes with chezmoi diff. Run chezmoi apply --interactive to apply them.'
