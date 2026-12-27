#!/usr/bin/env bash
set -euo pipefail

setup_dir=$(cd "$(dirname "$0")" && pwd)
while read -r manager package; do
  case "$manager" in
    ''|\#*) continue ;;
    go) go install "$package" ;;
    npm) npm install --global --prefix "$HOME/.local" "$package" ;;
    pipx)
      pipx install --force "$package" ;;
    gh)
      # Keep the existing gh dash entry point. Respect an already installed extension.
      extension=${package%@*}
      version=${package##*@}
      installed_extensions=$(gh extension list)
      if ! awk -v repo="$extension" '{for (i=1; i<=NF; i++) if ($i == repo) found=1} END {exit !found}' <<< "$installed_extensions"; then
        gh extension install "$extension" --pin "$version"
      fi ;;
    *) printf 'Unknown package manager: %s\n' "$manager" >&2; exit 1 ;;
  esac
done < "$setup_dir/tools.versions"

python_env="${XDG_DATA_HOME:-$HOME/.local/share}/coderabbit-dotfiles/neovim-python"
python3 -m venv "$python_env"
"$python_env/bin/python" -m pip install --disable-pip-version-check -r "$setup_dir/neovim-python.requirements"
editor_status=0
"$setup_dir/setup-editor.sh" || editor_status=$?

# Seed the existing tmux cheat-sheet shortcut even if an editor download failed.
cheats_dir=$(navi info cheats-path)
if [[ -z "$cheats_dir" || "$cheats_dir" != /* ]]; then
  printf 'Could not resolve the Navi cheats directory.\n' >&2
  exit 1
fi
cheats_repo="$cheats_dir/denisidoro__cheats"
if [[ ! -e "$cheats_repo" && ! -L "$cheats_repo" ]]; then
  mkdir -p "$cheats_dir"
  staging=$(mktemp -d "$cheats_dir/.cheats.XXXXXXXX")
  trap 'rm -rf -- "$staging"' EXIT
  git -C "$staging" init -q
  GIT_TERMINAL_PROMPT=0 git -C "$staging" fetch -q --depth 1 \
    https://github.com/denisidoro/cheats.git 1339965e9615ce00174cc308a41279d9c59aa75f
  git -C "$staging" -c core.hooksPath=/dev/null checkout -q --detach FETCH_HEAD
  mv -n "$staging" "$cheats_repo"
fi

exit "$editor_status"
