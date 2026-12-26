#!/bin/bash

# installer for dotfiles
function brew_shellenv() {
	if [ "$answer" = "n" ] && [ -x "$HOME/homebrew/bin/brew" ]; then
		eval "$("$HOME"/homebrew/bin/brew shellenv)"
	else
		if [[ $OSTYPE == 'darwin'* ]]; then
			if [ -x /opt/homebrew/bin/brew ]; then
				eval "$(/opt/homebrew/bin/brew shellenv)"
			else
				eval "$(/usr/local/bin/brew shellenv)"
			fi
		else
			test -d /home/linuxbrew/.linuxbrew && eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"
		fi
	fi
}

set -eo pipefail
cd "$HOME" || exit 1

# ask the user whether they want to use system's homebrew or use a local install
echo "Do you want to use the system's homebrew? (recommended) [Y/n]"
read -r answer
if [ "$answer" = "n" ]; then
	echo "Installing local homebrew..."
	if [ ! -x "$HOME/homebrew/bin/brew" ]; then
		mkdir homebrew
		curl -fsSL https://github.com/Homebrew/brew/tarball/master | tar xz --strip 1 -C homebrew
	fi
else
	if [ ! -x /opt/homebrew/bin/brew ] && [ ! -x /usr/local/bin/brew ] &&
	   [ ! -x /home/linuxbrew/.linuxbrew/bin/brew ]; then
		echo "Installing system homebrew..."
		installer=$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)
		/bin/bash -c "$installer"
	fi
fi

brew_shellenv

# install github cli
brew install gh
# install chezmoi
brew install chezmoi
# install zsh
brew install zsh
# install gum
brew install gum
zsh_path=$(command -v zsh)
if ! grep -Fxq -- "$zsh_path" /etc/shells; then
	printf '%s\n' "$zsh_path" | sudo tee -a /etc/shells >/dev/null
fi
if [ "$SHELL" != "$zsh_path" ]; then
	chsh -s "$zsh_path"
fi

if ! gh auth status --hostname github.com >/dev/null 2>&1; then
	echo "Authenticating with GitHub..."
	gh auth login --hostname github.com
fi

if [ ! -e "$HOME/.gitconfig_local" ] && [ ! -L "$HOME/.gitconfig_local" ]; then
	email=$(gum input --placeholder "Please enter your CodeRabbit email address")
	name=$(gum input --placeholder "Please enter your name")
	git config --file "$HOME/.gitconfig_local" user.name "$name"
	git config --file "$HOME/.gitconfig_local" user.email "$email"
fi

if [[ "$(gh config get git_protocol --host github.com 2>/dev/null)" == ssh ]]; then
	dotfiles_origin=ssh://git@github.com/coderabbitai/dotfiles.git
else
	dotfiles_origin=https://github.com/coderabbitai/dotfiles.git
fi
# Before the managed Git config is applied, make HTTPS credentials available
# only to this clone. Keep an existing source checkout and its configured remote.
if [[ ! -d "$(chezmoi source-path)/.git" ]]; then
	GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=credential.https://github.com.helper \
		GIT_CONFIG_VALUE_0='!gh auth git-credential' chezmoi init "$dotfiles_origin"
fi
chezmoi apply -v

# Initial machine setup is explicit and separate from updating dotfiles.
echo "Installing workstation dependencies..."
~/sw/bin/sync_brews.sh || exit 1

echo "Setup complete. Open a new terminal to load the configuration."
