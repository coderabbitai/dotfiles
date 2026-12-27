#!/bin/sh
# Publish only a change marker. Shells still read the values from tmux.
set -eu
socket=$1
server=$2
stamp=$socket.coderabbit-env
test -S "$socket"
test ! -d "$stamp"
temporary=
published=false
cleanup() {
  if [ "$published" = false ]; then
    rm -f -- "$stamp" || :
  fi
  if [ -n "$temporary" ]; then
    rm -f -- "$temporary" || :
  fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
temporary=$(mktemp "$stamp.XXXXXXXX")
printf '%s %s\n' "$server" "${temporary##*.}" > "$temporary"
mv -f -- "$temporary" "$stamp"
published=true
