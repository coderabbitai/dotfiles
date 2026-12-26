#!/usr/bin/env bash
set -euo pipefail

if [[ "$OSTYPE" != darwin* ]]; then
  printf 'iTerm2 setup requires macOS.\n' >&2
  exit 1
fi
if [[ "${1:-}" != --integration && $# != 0 ]]; then
  printf 'Usage: %s [--integration]\n' "${0##*/}" >&2
  exit 2
fi

assets=$(cd "$(dirname "$0")/.." && pwd)
if [[ "${1:-}" == --integration ]]; then
  # The upstream script edits shell startup files. Keep it explicitly opt-in.
  installer=$(curl -fsSL https://iterm2.com/shell_integration/install_shell_integration_and_utilities.sh)
  bash -c "$installer"
  exit 0
fi

profile_dir="$HOME/Library/Application Support/iTerm2/DynamicProfiles"
python_env="${XDG_DATA_HOME:-$HOME/.local/share}/coderabbit-dotfiles/iterm2-python"
mkdir -p "$profile_dir"
cp "$assets/iterm2_gruvbox.json" "$profile_dir/"
python3 -m venv "$python_env"
"$python_env/bin/python" -m pip install --disable-pip-version-check 'iterm2==2.33'
"$python_env/bin/python" "$assets/iterm2_default.py"
printf 'yes\n' > "$HOME/.iterm2_profile_check_v2"
