#!/bin/sh
# Bootstrap missing managed plugins. TPM's manual shortcuts still work.
set -eu
plugin_dir=$1
mkdir -p "$plugin_dir"
scratch=$(mktemp -d "$plugin_dir/.bootstrap.XXXXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
trap 'exit 1' HUP INT TERM
deadline=$(command -v gtimeout || command -v timeout)
export GIT_TERMINAL_PROMPT=0

# Install TPM last so a partial bootstrap can retry on the next launch.
while read -r repo revision; do
	name=${repo##*/}
	[ ! -e "$plugin_dir/$name" ] || continue
	# Retain the upstream branch so TPM's explicit update command still works.
	"$deadline" -k 5 45 git clone -q --no-checkout "https://github.com/$repo.git" "$scratch/$name" </dev/null
	git -C "$scratch/$name" reset --quiet --hard "$revision"
	mv -n "$scratch/$name" "$plugin_dir/"
done <<'PLUGINS'
tmux-plugins/tmux-yank acfd36e4fcba99f8310a7dfb432111c242fe7392
tmux-plugins/tmux-sensible 25cb91f42d020f675bb0a2ce3fbd3a5d96119efa
tmux-plugins/tmux-resurrect cff343cf9e81983d3da0c8562b01616f12e8d548
jaclu/tmux-menus 1943234dcb00b70595dc5662b70651896aa8823e
MunifTanjim/tmux-suspend 1a2f806666e0bfed37535372279fa00d27d50d14
MunifTanjim/tmux-mode-indicator 7027903adca37c54cb8f5fa99fc113b11c23c2c4
sainnhe/tmux-fzf ad64bb663096d497a8500469ecc64e9598058242
roosta/tmux-fuzzback 0aafeeec4555d7b44a5a2a8252f29c238d954d59
olimorris/tmux-pomodoro-plus f1b76b760157f4521d5c05ec64ac70ecd34cfb46
wfxr/tmux-fzf-url 7c4838e95fde660b7f2aaf514323ac8498e0d4f4
tmux-plugins/tpm e261deb1b47614eed3400089ce7197dc68acc4eb
PLUGINS
