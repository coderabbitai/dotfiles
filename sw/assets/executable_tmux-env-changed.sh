#!/bin/sh
# Publish only a change marker. Shells still read the values from tmux.
set -eu
socket=$1
stamp=$socket.coderabbit-env
test -S "$socket"
test ! -d "$stamp"
temporary=$(mktemp "$stamp.XXXXXXXX")
trap 'rm -f -- "$temporary"' EXIT
printf '%s\n' "${temporary##*.}" > "$temporary"
mv -f -- "$temporary" "$stamp"
