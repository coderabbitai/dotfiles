#!/usr/bin/env zsh

# Run all Homebrew installs in non-interactive mode.
export HOMEBREW_NO_ASK=1

# Trust only sources named by this setup. Keep Terraform at formula scope.
trust_configured_brews() {
  local tap_list tap
  local -a installed_taps trusted_taps
  tap_list=$(brew tap) || return 1
  installed_taps=( "${(@f)tap_list}" )
  for tap in molovo/revolver claui/whence noahgorstein/tap anomalyco/tap; do
    if (( ${installed_taps[(Ie)$tap]} )); then
      trusted_taps+=( "$tap" )
    fi
  done
  if (( ${#trusted_taps} )); then
    brew trust --tap "${trusted_taps[@]}" || return 1
  fi
  if (( ${installed_taps[(Ie)hashicorp/tap]} )); then
    brew trust --formula hashicorp/tap/terraform || return 1
  fi
}

upgrade_brews() {
  # Update Homebrew itself first so older versions acquire the trust command.
  brew update && trust_configured_brews && brew upgrade && brew cleanup
}

if [[ "${1-}" == --upgrade-only ]]; then
  upgrade_brews
  exit $?
fi

# Full setup is explicit. The updater never runs bundle or the tooling installer.
typeset -a PACKAGES CASKS
# Older personal configs can still add packages or run their own explicit setup.
if [[ -r "$HOME/.brew_local" ]]; then
  source "$HOME/.brew_local"
fi
setopt errexit
brewfile="$HOME/sw/assets/workstation/Brewfile"
brew update
export HOMEBREW_NO_AUTO_UPDATE=1
configured_taps=$(brew bundle list --tap --file="$brewfile")
for tap in "${(@f)configured_taps}"; do
  brew tap "$tap"
done
trust_configured_brews
brew bundle install --no-upgrade --file="$brewfile"

if (( ${#PACKAGES} )); then
  HOMEBREW_NO_INSTALL_UPGRADE=1 brew install --formula "${PACKAGES[@]}"
fi
if [[ "$OSTYPE" == darwin* ]] && (( ${#CASKS} )); then
  HOMEBREW_NO_INSTALL_UPGRADE=1 brew install --cask "${CASKS[@]}"
fi

"$HOME/sw/assets/workstation/install-tools.sh"
if [[ ! -r "$HOME/.local/share/zinit/zinit.git/zinit.zsh" ]]; then
  print 'The automatic updater starts the stable Zinit cooldown.'
fi
print 'Workstation setup complete.'
