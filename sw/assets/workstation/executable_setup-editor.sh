#!/bin/sh
set -eu

# Provision only missing plugins through the same pinned manifest the editor uses.
export GIT_TERMINAL_PROMPT=0
case "${1:-nvim}" in
  nvim)
    exec nvim --headless -u "$HOME/.config/nvim/init.vim" -n -i NONE \
      --cmd 'let g:dotfiles_provision_editor = 1' '+qa!'
    ;;
  vim)
    exec vim -Nu "$HOME/.vimrc" -n -i NONE -es \
      --cmd 'let g:dotfiles_provision_editor = 1' '+qa!'
    ;;
  *)
    printf 'Usage: %s [nvim|vim]\n' "$0" >&2
    exit 2
    ;;
esac
