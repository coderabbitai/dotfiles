# CodeRabbit Dotfiles

![CodeRabbit Neovim](./sw/assets/vim.png)

## Introduction

Welcome to CodeRabbit optimized development environment that is well integrated
with our stack.

## Setup

We use [chezmoi](https://www.chezmoi.io) to manage CodeRabbit dotfiles in your
home directory.

### Automatic Setup

```
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/coderabbitai/dotfiles/master/sw/assets/executable_install.sh)"
```

### Manual Setup

```
cd $HOME
chezmoi init git@github.com:coderabbitai/dotfiles.git
# show diff of changes that will be made
chezmoi diff
# If you are happy with the changes, apply away!
chezmoi apply -v
```

Open a new terminal after setup to load the updated shell configuration. On an existing machine the installer reuses your GitHub authentication and Git identity when present.

Use `gh auth login` to authenticate and select HTTPS or SSH. Bulk clone uses
that selection. Existing checkouts use their saved remote URLs. If a checkout
previously relied on the shared URL rewrite, set that checkout's remote to its
preferred HTTPS or SSH URL. SSH requires an authorized GitHub key.

## Git setup

### Username and local settings

Provide username and email address by creating `.gitconfig_local` e.g.

```
[user]
  name = Harjot Gill
  email = harjot@coderabbit.ai
[github]
   user = <github user name>
```

The HTTPS credential helper uses your GitHub CLI login. Keep secrets in your
local credential store.

### Sync repositories

**Sync CodeRabbit Repos** and **Sync FluxNinja Repos** in the tmux picker clone
missing repositories and fast-forward clean checkouts on their default
tracking branch. Checkouts with local changes, local commits, feature branches,
or an in-progress Git operation are skipped. These commands only sync
repositories. Run any dependency or hook setup from the project that needs it.

Use `pull_all.sh "$HOME/Work/coderabbitai"` to sync existing checkouts without
discovering or cloning new repositories.

## Preparing your terminal

- **Nerd fonts**: Use a Nerd Font such as Hack in your terminal profile for
  Neovim icons. The macOS Brewfile installs the bundled fonts. On Linux, install
  the font you want with your system package manager.
- **Terminal colors**: See the section about [colors](#colors).

## Homebrew

Run `~/sw/bin/sync_brews.sh` for explicit workstation setup. It installs the
shared [Brewfile](sw/assets/workstation/Brewfile) and the developer tools pinned
in [tools.versions](sw/assets/workstation/tools.versions). Existing Homebrew
packages keep their versions during setup. Personal packages can still go in
`~/.brew_local` via the `PACKAGES` and `CASKS` arrays. The scheduled updater
continues to run Homebrew upgrades.

Python CLIs install through pipx. Neovim's Python provider has a dedicated
virtual environment. For project dependencies, create a project virtual
environment. Keep any existing project and editor settings in place.

### Optional terminal setup

- Run `~/sw/assets/workstation/setup-iterm2.sh` to install and select the bundled
  iTerm2 profile. Enable the iTerm2 Python API before running it. Use
  `--integration` for the separate upstream shell integration installer.
- Shell startup never deletes caches. Use `go clean -cache -testcache` to clear
  Go's build and test cache, or `docker builder prune` to clean the builder cache.

### Local checks

Run `zsh -f .tests/updates.zsh` and `python3 .tests/workflow.py` from a checkout.
These tests use temporary home directories, disposable Git repositories and
stubbed package managers.

## Updates

Interactive shells check for updates in the background every seven days by
default. Set `SYSTEM_UPDATE_DAYS` in `~/.zshrc_local` to change that interval.
Automatic updates require the CodeRabbit dotfiles origin. The next shell
can retry a failed run after an hour. The tmux picker’s **Autoupdate Dotfiles
Environment** and `~/sw/bin/autoupdate.zsh --force` still run immediately.

Both paths apply Chezmoi, run `~/.autoupdate_local.zsh` if present, upgrade
Homebrew packages, check stable Zinit and zsh-vi-mode releases, refresh tldr
and reload tmux when available. The updater closes stdin and limits the time
each step can take using `gtimeout` or `timeout`. Keep local hooks noninteractive.
The picker shows progress and failures. Detailed output for the latest two
runs lives in `${XDG_STATE_HOME:-$HOME/.local/state}/coderabbit-dotfiles/`
as `autoupdate.log` and `autoupdate.log.previous`.

Homebrew trusts the taps listed in the setup script and the specific HashiCorp
Terraform formula. Bulk npm, pip and editor upgrades stay outside the updater.
tmux loads installed plugins without updating them. Open shells and editors
keep their current configuration. New ones pick up the updated files.

Use `~/sw/bin/autoupdate.zsh --zinit` or `~/sw/bin/autoupdate.zsh --vi-mode`
to update either dependency separately.

Each third-party release commit must have been visible to this machine for 14 days.
Changing the candidate restarts the wait. This gives upstream time to
withdraw a bad release. Upstream commit dates do not count toward the wait.

On a fresh machine, use the Zinit command to start the cooldown before setting
up the interactive shell. The shell uses Zsh's built-in vi keys until a
cooled-down zsh-vi-mode release is installed. Other installed Zinit plugins
and Neovim extensions stay at their current versions. New managed Vim, Zinit,
and tmux plugin installs use the revisions recorded in the dotfiles. Existing
plugin checkouts stay in place through routine updates. The workstation setup script
`~/sw/bin/sync_brews.sh` remains an explicit way to install other dependencies.

## zshrc

You can provide additional zshrc settings by adding them to:
`$HOME/.zshrc_local`

![zsh](./sw/assets/zsh.png)

### Features

- Fuzzy menus: Fuzzy menus are available for command completion (press `TAB`)
  menus and command history (press `^r`).
- Completion files are read in place from `~/.completions`, Homebrew when
  present, and Zinit's pinned plugins. The default completion setup ignores
  insecure paths without prompting.
- Vi mode: Press `ESC` to enter Vi `NORMAL` mode. Cool tip - while in normal
  mode, press `vv` to switch to visual mode (it will open `nvim` editor) and in
  that mode you can use GitHub Copilot to build sophisticated commands using AI!
- Prompt flags: Type `yazpt_explain_git` to understand the meaning of various
  flags in the prompt. The default Git segment refreshes in the background
  so you can type while Git scans the working tree. Set
  `ZSH_ASYNC_GIT_PROMPT=false` in `~/.zshrc_local` to wait for Git at each prompt.
- Forgit: You can use `forgit` as an interactive frontend for various git
  commands. E.g. try `git forgit log`.
- Desktop notifications: The dotfiles ship [zsh-notify](https://github.com/marzocchi/zsh-notify/tree/9c1dac81a48ec85d742ebf236172b4d92aab2f3f)
  with Ghostty support on macOS. It uses the same `terminal-notifier` package
  as iTerm2 and Apple Terminal.
- iTerm2 integration: On macOS, please install iTerm2 shell
  [integration](https://iterm2.com/documentation-shell-integration.html) to use
  nice features such as navigating marks in prompt.

## tmux

Use tmux 3.2 or newer for popup menus and fuzzy pickers.

![tmux Menu](./sw/assets/tmux-menu.png)
![tmux Fuzzy Menu](./sw/assets/tmux-fzf.png)

`tmux` sessions are automatically started as part of `.zshrc` execution. You
will be shown an option to join an existing detached session if they exist,
otherwise a new session will be created and attached to.

### Features

- Prefix: `C-a` or `C-b`
- Fuzzy menu: Press `C-a C-Space` to access fuzzy menu for quick tmux management
  and shortcuts to various commands.
- tmux menu: Press `F12` to access tmux session/window/pane management menu.
- Nested tmux sessions (e.g. remote ssh): Press `F1` to suspend/unsuspend local
  tmux.
- [Smug](https://github.com/ivaaaan/smug): Define and orchestrate tmux sessions
  with smug. e.g. use smug to start/stop local dev Kubernetes cluster and so on.
- Fuzzy search tmux terminal buffer: Press `C-a C-/`
- Vi bindings are enabled in tmux copy mode
- Facebook PathPicker: Press `C-a C-P` to select any line from scrollback buffer
  (e.g. git status) and use those in another command.
- Urlview: Press `C-a C-U` to select any url in scrollback buffer and open in
  browser.

## Neovim

This environment is highly tuned towards providing a modern neovim/vim setup for
development using modern languages such as Golang, Typescript etc.

Editor startup uses the plugins already installed. Workstation setup installs
missing Neovim plugins from the pinned manifest. You can run that part on its
own with `~/sw/assets/workstation/setup-editor.sh`, or pass `vim` to set up Vim.

![Fuzzy Menu](./sw/assets/fuzzymenu.png)

![IDE](./sw/assets/vim_ide.png)

### vimrc

You can provide additional `vimrc` settings by adding them to:
`$HOME/.vimrc_local`. You can also use **FuzzyMenu** (`<space><space>`) to tweak
and persist local settings. In addition, you can provide additional vim plugins
by adding them to `$HOME/.vimrc_plugins`.

Several `colorschemes` are bundled and `gruvbox` is chosen by default. You can
override `colorscheme` by providing `let colorscheme = <colorscheme>` in your
`.vimrc_local` file.

Neovim highlights with installed Treesitter parsers. Install additional
languages explicitly with `:TSInstall`.

See `.vimrc` file for available `colorschemes`. Also see
`~/.config/nvim/init.vim` for Neovim specific settings.

### Discoverability of commands and plugins

- Landing page for new tabs contains several useful links that help with
  discoverability.
- Press `<space><space>` (double space) or `Shift + LeftMouse` click to open a
  contextual FuzzyMenu for the word under cursor or selection.

### AI-based autocompletion

- GitHub Copilot - Type `:Copilot setup` in Neovim to set up.
- CodeGPT - Just highlight the code and press `<space><space>` to see CodeGPT
  options in the FuzzyMenu. You must provide `OPENAI_API_KEY` environment
  variable in your `.zshrc_local` to use this feature.

### LanguageTool

If you have LanguageTool Premium, you can provide `LANGTOOL_HTTP_URI`,
`LANGTOOL_USERNAME` and `LANGTOOL_API_KEY` environment variables to use the
language server in Neovim.

## Colors

Unlike `nvim` which allows setting themes easily via `.vimrc_local`, color
themes for terminal interface are spread across multiple settings.

- **Terminal theme** -
  - macOS: For iTerm2, the option will be provided to install bundled profile
    that contains font/color settings. If you do not wish to install the
    profile, then the colors will be set via terminal escape codes unless
    `SET_TERMINAL_COLORS` is set to `false` in your `.zshrc_local`.
  - Linux: Colors will be set automatically using terminal escape codes unless
    `SET_TERMINAL_COLORS` is set to `false` in your `.zshrc_local`.
    Alternatively, you can install default color profile using
    `$HOME/sw/assets/install_gruvbox.sh`. Make sure to set `SET_TERMINAL_COLORS`
    to `false` in your `.zshrc_local` if you would like to use terminal's color
    profiles.
- tmux theme - See `.tmux.conf.settings` for example configuration and override
  it in your personal `.tmux.conf_local` file. The tmux theme configures the
  tmux status line and not the terminal itself.
- bat theme (cat replacement) - Environment variable `BAT_THEME` sets the theme.
  See `bat --list-themes` to get the list. You can override this theme in your
  `.zshrc_local` file. Bat is used extensively for fzf previews, git pager
  (delta), less command filter and so on.
- FZF colors - Get and source color schemes from
  [base16-fzf](https://github.com/fnune/base16-fzf) in your
  `$HOME/.zshrc_local`.
- LS_COLORS - We use [vivid](https://github.com/sharkdp/vivid) to set the
  themes. Run `vivid themes` to get the list. You can override this theme in
  your `.zshrc_local` file.
- Git pager - See `.gitconfig_themes` to see the available themes. You can
  override them in your local `.gitconfig_local`.
- Fast Syntax Highlighting (zsh) - You can run `fast-theme -l` to get the list.
  To set the theme, first, override `FAST_WORK_DIR` environment variable in your
  `.zshrc` and point it to `$HOME/.config/fsh_local`. Next, run
  `fast-theme <theme>` to switch the theme.

Note: Currently all these settings are configured to match `gruvbox-dark` color
palette. But it's pretty easy to override them to match `onedark` or
[Nord](https://www.nordtheme.com)

Bonus:

- Slack Gruvbox - Paste this in your DM to Slackbot and click the
  `Switch sidebar theme` button.
  ` gruvbox dark #282828,#3c3836,#ebdbb2,#1d2021,#3e313c,#ebdbb2,#689d6a,#fb4934`

## Managing `*_local` override files

You can use [vcsh](https://github.com/RichiH/vcsh) utility to version local
files and sync them across machines.
