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
