"""Behavior checks that run without touching real checkouts or package managers."""
from contextlib import contextmanager
import os
from pathlib import Path
import pty
import re
import select
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest

ROOT = Path(__file__).resolve().parents[1]


class WorkflowTest(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.home = Path(scratch.name) / "fixture home"
        self.bin = self.home / "sw/bin"
        self.bin.mkdir(parents=True)
        (self.bin / "git").symlink_to(shutil.which("git"))
        self.trace = self.home / "calls"
        self.env = {
            "HOME": str(self.home),
            "PATH": f"{self.bin}:/usr/bin:/bin",
            "ZDOTDIR": str(self.home),
            "ZPROFILE_SOURCED": "1",
            "TERM": "xterm-256color",
            "TERM_PROGRAM": "ghostty",
            "TRACE": str(self.trace),
            "ASCII_WELCOME_ENABLED": "false",
            "START_TMUX": "false",
            "SET_TERMINAL_COLORS": "false",
            "TMPDIR": scratch.name,
            "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_CONFIG_GLOBAL": str(self.home / ".gitconfig"),
            "GIT_ALLOW_PROTOCOL": "file",
            "GIT_AUTHOR_NAME": "Fixture",
            "GIT_AUTHOR_EMAIL": "test@example.org",
            "GIT_COMMITTER_NAME": "Fixture",
            "GIT_COMMITTER_EMAIL": "test@example.org",
        }

    def copy(self, source, target, executable=False):
        path = self.home / target
        path.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ROOT / source, path)
        if executable:
            path.chmod(0o755)
        return path

    def stub(self, name, body):
        path = self.bin / name
        path.unlink(missing_ok=True)
        path.write_text("#!/bin/sh\n" + body + "\n")
        path.chmod(0o755)

    def run_command(self, *args, check=True):
        return subprocess.run(
            args, cwd=self.home, env=self.env, stdin=subprocess.DEVNULL,
            capture_output=True, text=True, timeout=12, check=check,
        )

    @contextmanager
    def terminal(self, cwd=None):
        master, slave = pty.openpty()
        with subprocess.Popen(
            [shutil.which("zsh"), "-di"], cwd=cwd or self.home, env=self.env,
            stdin=slave, stdout=slave, stderr=slave, start_new_session=True,
        ) as proc:
            os.close(slave)
            try:
                yield master, proc
            finally:
                # A startup subshell can outlive zsh, even after a clean exit.
                # start_new_session isolates this group from the test runner.
                try:
                    os.killpg(proc.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                finally:
                    os.close(master)

    def test_terminal_cleanup_stops_nested_shell_on_early_exit(self):
        (self.home / ".zshrc").write_text(
            "unsetopt monitor\n"
            "(trap '' HUP; print -r -- ready-for-cleanup; exec sleep 10) &\n"
            "wait\n"
        )
        with self.terminal() as (master, proc):
            self.read_terminal_until(master, b"ready-for-cleanup")
        deadline = time.monotonic() + 2
        while True:
            try:
                os.killpg(proc.pid, 0)
            except ProcessLookupError:
                break
            if time.monotonic() >= deadline:
                self.fail("terminal left a process behind in the fixture group")
            time.sleep(0.02)

    def read_terminal_until(self, master, marker):
        output = bytearray()
        deadline = time.monotonic() + 12
        while marker not in output and time.monotonic() < deadline:
            if select.select([master], [], [], 0.2)[0]:
                output.extend(os.read(master, 8192))
        self.assertIn(marker, output)
        return bytes(output)

    def interact(self, body=b"exit\n"):
        with self.terminal() as (master, proc):
            output = bytearray()
            os.write(master, body)
            deadline = time.monotonic() + 12
            while time.monotonic() < deadline:
                if not select.select([master], [], [], 0.2)[0]:
                    if proc.poll() is not None:
                        break
                    continue
                try:
                    data = os.read(master, 8192)
                except OSError:
                    break
                if not data:
                    break
                output.extend(data)
            proc.wait(timeout=1)
            self.assertEqual(proc.returncode, 0, output.decode(errors="replace"))
            return output.decode(errors="replace")

    def shell_fixture(self):
        for source, target in [
            ("dot_zshrc", ".zshrc"), ("dot_aliases", ".aliases"),
            ("sw/assets/executable_utils.zsh", "sw/assets/utils.zsh"),
            ("sw/assets/base16-gruvbox-dark-medium.config", "sw/assets/base16-gruvbox-dark-medium.config"),
            ("sw/assets/executable_insults.zsh", "sw/assets/insults.zsh"),
            ("sw/assets/zsh_cnf.zsh", "sw/assets/zsh_cnf.zsh"),
            ("sw/assets/zsh-prompt.zsh", "sw/assets/zsh-prompt.zsh"),
            ("sw/assets/zsh-notify/notify.plugin.zsh", "sw/assets/zsh-notify/notify.plugin.zsh"),
            ("sw/assets/zsh-notify/applescript/functions", "sw/assets/zsh-notify/applescript/functions"),
            ("sw/assets/zsh-notify/xdotool/functions", "sw/assets/zsh-notify/xdotool/functions"),
            ("sw/assets/zsh-snippets/oh-my-zsh/history.zsh", "sw/assets/zsh-snippets/oh-my-zsh/history.zsh"),
            ("sw/assets/zsh-snippets/oh-my-zsh/key-bindings.zsh", "sw/assets/zsh-snippets/oh-my-zsh/key-bindings.zsh"),
            ("sw/assets/zsh-snippets/fzf/_fzf", "sw/assets/zsh-snippets/fzf/_fzf"),
        ]:
            self.copy(source, target)
        # Avoid relying on the host terminal or process ancestry.
        self.stub("ps", "printf '1\n'")
        for name in ("curl", "sudo", "gum", "pip3", "docker"):
            self.stub(name, 'printf "unexpected %s\n" "$0" >> "$TRACE"; exit 97')

    def test_shell_starts_without_installing_or_prompting(self):
        self.shell_fixture()
        self.stub("autoupdate.zsh", 'printf "%s %s\n" "$1" "$SYSTEM_UPDATE_DAYS" >> "$TRACE"')
        (self.home / ".zshrc_local").write_text("SYSTEM_UPDATE_DAYS=14\nAUTO_CLEAR_CACHES=true\n")
        out = self.interact(b"print -r READY-${TERMINAL}-${+functions[term-notify]}; sleep 1; exit\n")
        self.assertIn("\r\nREADY-ghostty-1", out)
        self.assertNotIn("command not found", out)
        self.assertNotIn("unsupported environment", out)
        self.assertEqual(self.trace.read_text(), "--auto 14\n")

    def test_shell_refreshes_tmux_environment_only_when_it_changes(self):
        self.shell_fixture()
        marker = self.home / "socket,name.coderabbit-env"
        marker.write_text("123 first\n")
        self.env["TMUX"] = f"{self.home}/socket,name,123,0"
        self.env["MARKER"] = str(marker)
        self.stub("tmux", """test "$1" = show-environment || exit 97
          echo call >> "$TRACE"
          if test "$(cat "$MARKER")" = '123 first'; then
            printf '%s\n' 'SSH_AUTH_SOCK=/tmp/first socket' 'DO_NOT_IMPORT=bad'
          else
            printf '%s\n' '-SSH_AUTH_SOCK' 'DISPLAY=:42'
          fi""")
        out = self.interact(
            b'[[ $SSH_AUTH_SOCK == "/tmp/first socket" && -z $DO_NOT_IMPORT ]] || exit 91\n'
            b'print "123 second" > "$MARKER"\n'
            b'[[ ! -v SSH_AUTH_SOCK && $DISPLAY == :42 ]] || exit 92\n'
            b'print "456 stale" > "$MARKER"\n'
            b'true\n'
            b'true\n'
            b'exit 0\n'
        )
        self.assertNotIn("command not found", out)
        self.assertEqual(self.trace.read_text(), "call\n" * 5)

    def test_notification_fallback_omits_command_arguments(self):
        self.shell_fixture()
        self.stub("tput", "exit 0")
        result = self.run_command("zsh", "-f", "-c", r"""
source "$HOME/sw/assets/utils.zsh"
function zsh-notify() { print -r -- "$1 $(<&0)"; }
term-notify success 4 <<<'go test --token=fixture'
function zinit() { :; }
term-notify success 4 <<<'go test --shard=2'
""")
        self.assertEqual(result.stdout, "success Command finished\nsuccess go test --shard=2\n")

    def test_correction_command_loads_once_on_first_use(self):
        prompt = self.copy("sw/assets/zsh-prompt.zsh", "sw/assets/zsh-prompt.zsh")
        self.env["PROMPT_SCRIPT"] = str(prompt)
        self.stub("thefuck", """test "$1" = --alias || exit 98
          echo load >> "$TRACE"
          printf '%s\n' 'function fuck() { print -r -- "corrected:$1"; }'""")
        result = self.run_command("zsh", "-f", "-c", r"""
source "$PROMPT_SCRIPT"
_dotfiles_define_correction_command
[[ ! -e "$TRACE" ]] || exit 1
fuck 'first argument'
fuck second
""")
        self.assertEqual(result.stdout, "corrected:first argument\ncorrected:second\n")
        self.assertEqual(self.trace.read_text(), "load\n")

    def test_yazpt_leaves_completion_initialization_to_the_shell(self):
        helper = self.copy("sw/assets/zsh-prompt.zsh", "sw/assets/zsh-prompt.zsh")
        theme = self.home / "fixture theme.zsh"
        theme.write_text(
            'autoload -Uz compinit\ncompinit -u\n'
            'compdef _yazpt_preset_completion yazpt_load_preset\nreturn 17\n'
        )
        self.env.update(PROMPT_HELPER=str(helper), PROMPT_THEME=str(theme))
        result = self.run_command("zsh", "-f", "-c", r"""
source "$PROMPT_HELPER"
function compinit() { print -r -- "initializing $*"; }
function compdef() { print -r -- "registered $*"; }
_dotfiles_load_yazpt "$PROMPT_THEME"
[[ $? == 17 ]] || exit 1
compinit -i
""")
        self.assertEqual(result.stdout, "registered _yazpt_preset_completion yazpt_load_preset\ninitializing -i\n")

    @unittest.skipUnless(sys.platform == "darwin", "requires the macOS SDK hook")
    def test_gcloud_completion_loads_after_compdef(self):
        self.shell_fixture()
        self.env["HOMEBREW_PREFIX"] = str(self.home)
        sdk = self.home / "share/google-cloud-sdk"
        sdk.mkdir(parents=True)
        (sdk / "path.zsh.inc").write_text("SDK_PATH_LOADED=true\n")
        (sdk / "completion.zsh.inc").write_text(
            '[[ $SDK_PATH_LOADED == true ]] && (( $+functions[compdef] )) || return 1\n'
            'compdef _fixture_gcloud gcloud\n'
        )
        with self.terminal() as (master, proc):
            self.read_terminal_until(master, b"\x1b[?2004h")
            os.write(master, b'print -r -- "${_comps[gcloud]}"; exit 0\n')
            self.read_terminal_until(master, b"\r\n_fixture_gcloud")
            self.assertEqual(proc.wait(timeout=3), 0)

    def test_retired_brew_completion_cannot_shadow_system_functions(self):
        self.shell_fixture()
        self.env["HOMEBREW_PREFIX"] = str(self.home)
        zinit_home = self.home / ".local/share/zinit"
        completions = zinit_home / "completions"
        completions.mkdir(parents=True)
        (zinit_home / "zinit.git").mkdir()
        (zinit_home / "zinit.git/zinit.zsh").write_text(r"""
typeset -gA ZINIT=(
    HOME_DIR "$HOME/.local/share/zinit"
    COMPLETIONS_DIR "$HOME/.local/share/zinit/completions"
    PLUGINS_DIR "$HOME/.local/share/zinit/plugins"
)
fpath=("$ZINIT[COMPLETIONS_DIR]" "$fpath[@]")
function zinit() { :; }
function zicompinit() { (( ++fixture_compinits )); autoload -Uz compinit; compinit -i; }
function zicdreplay() { :; }
""")
        (zinit_home / "plugins/zsh-users---zsh-completions/src").mkdir(parents=True)
        late = self.home / "late-completions"
        late.mkdir()
        (late / "_late").write_text("#compdef late\n")
        retired = self.home / "Cellar/zsh/5.9.2/share/zsh/functions"
        (completions / "_setup").symlink_to(retired / "_setup")
        (completions / "_external").symlink_to(self.home / "external/_external")
        (completions / "_fzf").write_text("#compdef fzf\nprint legacy\n")
        installed = self.home / "Cellar/zsh/current/share/zsh/functions"
        installed.mkdir(parents=True)
        (installed / "_fixture").write_text("#compdef fixture\n")
        (completions / "_fixture").symlink_to(installed / "_fixture")
        with self.terminal() as (master, proc):
            self.read_terminal_until(master, b"\x1b[?2004h")
            os.write(
                master,
                b'print -r -- "core=${+functions[_setup]} custom=${_comps[fixture]}"; '
                b'fixture_fzf="$HOME/sw/assets/zsh-snippets/fzf"; fixture_cache="$ZINIT[COMPLETIONS_DIR]"; '
                b'(( ${fpath[(Ie)$fixture_fzf]} && ${fpath[(Ie)$fixture_fzf]} < ${fpath[(Ie)$fixture_cache]} )) || exit 90; '
                b'function _yazpt_preset_completion() { :; }; '
                b'compdef _yazpt_preset_completion yazpt_load_preset; '
                b'_dotfiles_refresh_completions; '
                b'[[ "$fixture_compinits:${_comps[yazpt_load_preset]}" == 1:_yazpt_preset_completion ]] || exit 91; '
                b'_dotfiles_zsh_completions="$HOME/late-completions"; _dotfiles_refresh_completions; '
                b'print -r -- "$fixture_compinits:${_comps[yazpt_load_preset]}:${_comps[late]}"; exit 0\n',
            )
            output = self.read_terminal_until(master, b"\r\n2:_yazpt_preset_completion:_late")
            self.assertIn(b"\r\ncore=1 custom=_fixture", output)
            self.assertEqual(proc.wait(timeout=3), 0)
        self.assertFalse((completions / "_setup").is_symlink())
        self.assertTrue((completions / "_fixture").is_symlink())
        self.assertTrue((completions / "_external").is_symlink())

    @unittest.skipUnless(shutil.which("tmux"), "requires tmux")
    def test_tmux_loads_vi_bindings_and_theme_with_custom_styles(self):
        config = self.copy("dot_tmux.conf", ".tmux.conf")
        self.copy("dot_tmux.conf.settings", ".tmux.conf.settings")
        self.copy("sw/assets/executable_tmux-env-changed.sh", "sw/assets/tmux-env-changed.sh", executable=True)
        (self.bin / "tmux").symlink_to(shutil.which("tmux"))
        plugin = self.home / ".tmux/plugins/tpm/tpm"
        plugin.parent.mkdir(parents=True)
        plugin.write_text("#!/bin/sh\nexit 0\n")
        plugin.chmod(0o755)
        self.env["TMUX_TMPDIR"] = self.env["TMPDIR"]
        self.env["SHELL"] = "/bin/sh"
        version = self.run_command("tmux", "-V").stdout
        release = re.search(r"(\d+)\.(\d+)", version)
        if release and tuple(map(int, release.groups())) < (2, 4):
            self.skipTest("modern copy-mode-vi table requires tmux 2.4")
        (self.home / ".tmux.conf_local").write_text(
            'tmux_conf_theme_window_status_bell_fg="#ff5500"\n'
            'tmux_conf_theme_window_status_bell_attr="blink,bold"\n'
        )
        def wait_for_generation(marker, previous=None):
            deadline = time.monotonic() + 3
            while time.monotonic() < deadline:
                if marker.exists():
                    generation = marker.read_text()
                    if generation and generation != previous:
                        return generation
                time.sleep(0.02)
            self.fail("tmux did not publish an environment generation")

        try:
            self.run_command("tmux", "-f", str(config), "new-session", "-d", "-s", "first", "/bin/sleep", "20")
            socket = self.run_command("tmux", "display-message", "-p", "#{socket_path}").stdout.strip()
            marker = Path(f"{socket}.coderabbit-env")
            initial_marker = wait_for_generation(marker)
            server = self.run_command("tmux", "display-message", "-p", "#{pid}").stdout.strip()
            self.assertEqual(initial_marker.split()[0], server)
            self.run_command("tmux", "set-environment", "SSH_AUTH_SOCK", "/tmp/fixture-ssh")
            changed = wait_for_generation(marker, initial_marker)
            self.run_command("tmux", "new-session", "-d", "-s", "second", "/bin/sleep", "20")
            wait_for_generation(marker, changed)
            split = self.run_command(
                "tmux", "split-window", "-d", "-P", "-F", "#{pane_id}", "-t", "first:", "/bin/sleep", "20",
            ).stdout.strip()
            before_move = marker.read_text()
            self.run_command("tmux", "join-pane", "-d", "-s", split, "-t", "second:")
            wait_for_generation(marker, before_move)
            self.stub("mktemp", "exit 1")
            publisher = self.home / "sw/assets/tmux-env-changed.sh"
            result = self.run_command(publisher, socket, server, check=False)
            self.assertNotEqual(result.returncode, 0)
            self.assertFalse(marker.exists())
            copy_keys = self.run_command("tmux", "list-keys", "-T", "copy-mode-vi").stdout
            self.assertRegex(copy_keys, r"\bv\s+send-keys -X begin-selection")
            self.assertRegex(copy_keys, r"\bC-v\s+send-keys -X rectangle-toggle")
            prefix = self.run_command("tmux", "list-keys", "-T", "prefix").stdout
            self.assertRegex(prefix, r"\bC-c\s+command-prompt -p new-session")
            style = self.run_command("tmux", "show-options", "-gv", "window-status-format").stdout
            self.assertIn("#{?window_bell_flag,#[fg=#ff5500],}", style)
            self.assertIn("#{?window_bell_flag,#[blink],}", style)
            self.assertIn("#{?window_bell_flag,#[bold],}", style)
            self.assertIn("#{?window_activity_flag,#[none],}", style)
        finally:
            self.run_command("tmux", "kill-server", check=False)

    def test_tmux_reload_reports_unrecoverable_binding_failure(self):
        config = ROOT / "dot_tmux.conf"
        self.stub("tmux", """case "$1" in
          -V) echo 'tmux 3.8' ;;
          display) echo active ;;
          list-keys) echo 'bind-key -T prefix C-c new-session' ;;
          source-file) echo 'fixture binding load failed' >&2; exit 7 ;;
          run) case "$*" in *__apply_plugins*) echo 'plugins' >> "$TRACE" ;; esac ;;
        esac""")
        script = subprocess.run(
            ["cut", "-c3-", str(config)], capture_output=True, text=True, check=True,
        ).stdout
        result = subprocess.run(
            ["sh", "-s", "_apply_configuration"], input=script, cwd=self.home,
            env=self.env, capture_output=True, text=True, timeout=12,
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("fixture binding load failed", result.stderr)
        self.assertEqual(self.trace.read_text(), "plugins\n")

    def test_notification_prefilter_is_specific_to_the_selected_notifier(self):
        assets = "sw/assets/zsh-notify"
        plugin = self.copy(f"{assets}/notify.plugin.zsh", f"{assets}/notify.plugin.zsh")
        self.copy(f"{assets}/applescript/functions", f"{assets}/applescript/functions")
        self.env["TERM_PROGRAM"] = "iTerm.app"
        self.env["NOTIFY_PLUGIN"] = str(plugin)
        result = self.run_command("zsh", "-f", "-c", r"""
source "$NOTIFY_PLUGIN"
function accept() { [[ $1 == 'go test' ]]; }
function selected() { print -r -- "$1 $(<&0)" >> "$TRACE"; }
function custom() { print -r -- "custom $(<&0)" >> "$TRACE"; }
zstyle ':notify:*' error-log "$HOME/notify.log"
zstyle ':notify:*' check-focus no
zstyle ':notify:*' command-complete-timeout 0
zstyle ':notify:*' notifier selected
zstyle ':notify:selected' prefilter accept
zsh-notify-before-command ':'
zsh-notify-after-command
[[ ! -e "$HOME/notify.log" && ! -e "$TRACE" ]] || exit 1
zsh-notify-before-command 'go test'
false
zsh-notify-after-command
zstyle ':notify:*' notifier custom
zsh-notify-before-command ':'
zsh-notify-after-command
""")
        self.assertEqual(result.stderr, "")
        self.assertEqual(self.trace.read_text(), "error go test\ncustom :\n")

    def test_git_prompt_keeps_input_and_discards_results_from_previous_directory(self):
        self.shell_fixture()
        (self.home / "first").mkdir()
        (self.home / "second").mkdir()
        (self.home / ".zshrc_local").write_text(r"""
YAZPT_VCS_ORDER=(git)
YAZPT_LAYOUT=$_dotfiles_prompt_layout
YAZPT_RLAYOUT='<exectime>'
function @yazpt_segment_git() {
    # Block the first directory's worker until after we change directories.
    if [[ "${PWD:t}" == first ]]; then
        for attempt in {1..750}; do
            [[ -e "$HOME/release-first" ]] && break
            sleep .02
        done
        yazpt_state[git]=stale-branch
    elif [[ -e "$HOME/release-second" ]]; then
        yazpt_state[git]="second-branch-optional-locks-$GIT_OPTIONAL_LOCKS"
    fi
}
function @yazpt_segment_exit() {
    if [[ "$YAZPT_IGNORE_NEXT_EXIT_ERROR" == true ]]; then
        unset YAZPT_IGNORE_NEXT_EXIT_ERROR
        yazpt_state[exit]=0
    else
        yazpt_state[exit]=$yazpt_state[exit_code]
    fi
}
function .yazpt_parse_layout() {
    @yazpt_segment_git
    @yazpt_segment_exit
    PS1="[${PWD:t}:$yazpt_state[exit_code]:$yazpt_state[exit]:$yazpt_state[git]] > "
}
function precmd() {
    local -A yazpt_state=(exit_code "$?")
    .yazpt_parse_layout "$YAZPT_LAYOUT" PS1
}
_dotfiles_enable_async_git_prompt
""")

        with self.terminal(self.home / "first") as (master, proc):
            self.read_terminal_until(master, b"[first:0:0:] >")
            os.write(master, b"cd ../second; YAZPT_IGNORE_NEXT_EXIT_ERROR=true; false\n")
            self.read_terminal_until(master, b"[second:1:0:] >")
            os.write(master, b"print -r -- entered")
            (self.home / "release-second").touch()
            (self.home / "release-first").touch()
            redraw = self.read_terminal_until(master, b"[second:1:0:second-branch-optional-locks-0] >")
            self.assertNotIn(b"stale-branch", redraw)
            os.write(master, b"-intact; exit 0\n")
            self.read_terminal_until(master, b"\r\nentered-intact")
            deadline = time.monotonic() + 4
            while proc.poll() is None and time.monotonic() < deadline:
                if select.select([master], [], [], 0.2)[0]:
                    try:
                        os.read(master, 8192)
                    except OSError:
                        break
            self.assertEqual(proc.wait(timeout=1), 0)

    def test_shell_attaches_selected_tmux_session(self):
        self.shell_fixture()
        self.env["START_TMUX"] = "true"
        self.stub("tmux", """case "$1" in
          list-sessions) printf '%s\n' '$7 session with spaces' ;;
          -u) printf '%s\n' "$*" >> "$TRACE" ;;
          *) exit 1 ;;
        esac""")
        self.stub("fzf", 'cat >/dev/null; printf "%s\n" \'$7 session with spaces\'')
        self.interact()
        self.assertEqual(self.trace.read_text(), "-u attach -t $7\n")

    def test_shell_preserves_tmux_picker_commands(self):
        settings = (ROOT / "dot_tmux.conf.settings").read_text()
        for label, command in [
            ("Autoupdate Dotfiles Environment", "autoupdate.zsh --force"),
            ("Sync CodeRabbit Repos", "sync_coderabbitai.sh"),
            ("Sync FluxNinja Repos", "sync_fluxninja.sh"),
        ]:
            lines = [line for line in settings.splitlines() if label in line]
            self.assertEqual(len(lines), 1)
            self.assertIn(f"win_split -a '{command}'", lines[0])

    def test_editors_start_when_vim_plug_is_unavailable(self):
        self.copy("dot_vimrc", ".vimrc")
        self.copy("dot_config/nvim/init.vim", ".config/nvim/init.vim")
        self.stub("curl", 'printf "%s\n" "curl attempted" >> "$TRACE"; exit 28')
        result = self.run_command(shutil.which("vim"), "-Nu", str(self.home / ".vimrc"), "-n", "-i", "NONE", "-es", "-V1", "+qa!")
        self.assertEqual(result.returncode, 0)
        self.assertIn("setup-editor.sh vim to install them", result.stderr)
        result = self.run_command(shutil.which("nvim"), "--headless", "-n", "-i", "NONE", "+qa!")
        self.assertIn("Starting without plugins", result.stderr)
        self.assertNotIn("Error in", result.stderr)
        self.assertFalse(self.trace.exists())
        setup = self.copy("sw/assets/workstation/executable_setup-editor.sh", "setup-editor.sh", executable=True)
        (self.bin / "nvim").symlink_to(shutil.which("nvim"))
        result = self.run_command(str(setup), check=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Could not install vim-plug", result.stderr)
        self.assertEqual(self.trace.read_text().splitlines(), ["curl attempted"])


    def test_git_uses_the_configured_transport(self):
        self.copy("dot_gitconfig", ".gitconfig")
        for remote in (
            "https://github.com/coderabbitai/example.git",
            "git@github.com:coderabbitai/example.git",
            "ssh://git@github.com/coderabbitai/example.git",
        ):
            self.assertEqual(self.run_command("git", "ls-remote", "--get-url", remote).stdout.strip(), remote)
        self.assertIn(
            "!gh auth git-credential",
            self.run_command("git", "config", "--get-urlmatch", "credential.helper", "https://github.com").stdout,
        )

    def test_clone_uses_github_cli_transport(self):
        for protocol, expected in [
            ("https", "https://github.com/demo/example.git"),
            ("ssh", "ssh://git@github.com/demo/example.git"),
        ]:
            self.stub("gh", f'case "$1" in config) echo {protocol} ;; repo) echo example ;; esac')
            self.stub("git", 'printf "%s\\n" "$*" >> "$TRACE"')
            self.trace.unlink(missing_ok=True)
            self.run_command("bash", ROOT / "sw/bin/executable_gh_clone_all.sh", "demo", self.home / "work")
            self.assertIn(f"clone --quiet -- {expected}", self.trace.read_text())

    def test_workstation_setup_trusts_taps_before_install(self):
        self.copy("sw/assets/workstation/Brewfile", "sw/assets/workstation/Brewfile")
        self.copy(
            "sw/assets/workstation/executable_install-tools.sh",
            "sw/assets/workstation/install-tools.sh",
            executable=True,
        )
        self.copy("sw/assets/workstation/tools.versions", "sw/assets/workstation/tools.versions")
        self.copy(
            "sw/assets/workstation/neovim-python.requirements",
            "sw/assets/workstation/neovim-python.requirements",
        )
        self.copy("sw/assets/workstation/executable_setup-editor.sh", "sw/assets/workstation/setup-editor.sh", executable=True)
        self.stub("nvim", 'printf "%s\n" "editor provisioned" >> "$TRACE"; exit "${EDITOR_STATUS:-0}"')
        (self.home / ".brew_local").write_text(
            'PACKAGES+=( fixture-formula )\n'
            '[[ "$OSTYPE" == darwin* ]] && CASKS+=( fixture-cask )\n'
        )
        self.stub("brew", r"""
printf "brew %s
" "$*" >> "$TRACE"
case "$1 $2" in
  'bundle list'|'tap ') printf '%s
' anomalyco/tap hashicorp/tap ;;
  'install --formula'|'install --cask') test "$HOMEBREW_NO_INSTALL_UPGRADE" = 1 ;;
esac
""")
        for name in ("go", "npm", "pipx"):
            self.stub(name, 'printf "%s %s\\n" "$0" "$*" >> "$TRACE"')
        self.stub("gh", 'printf "gh %s\\n" "$*" >> "$TRACE"; [ "$2" != list ] || printf "gh dash dlvhdr/gh-dash v4.25.2\\n"')
        self.stub("navi", 'echo "navi cheats" >> "$TRACE"; printf "%s\\n" "$HOME/cheats"; exit "${NAVI_STATUS:-0}"')
        (self.home / "cheats/denisidoro__cheats").mkdir(parents=True)
        self.stub("python3", r"""
test "$1 $2" = '-m venv'
mkdir -p "$3/bin"
cat > "$3/bin/python" <<'SH'
#!/bin/sh
printf "venv Python %s
" "$*" >> "$TRACE"
SH
chmod +x "$3/bin/python"
""")
        self.run_command(shutil.which("zsh"), "-f", ROOT / "sw/bin/executable_sync_brews.sh")
        calls = self.trace.read_text()
        self.assertLess(calls.index("brew trust --formula hashicorp/tap/terraform"), calls.index("brew bundle install --no-upgrade"))
        self.assertIn("brew install --formula fixture-formula", calls)
        if sys.platform == "darwin":
            self.assertIn("brew install --cask fixture-cask", calls)
        else:
            self.assertNotIn("brew install --cask", calls)
        self.assertIn("pipx install --force pre-commit==", calls)
        self.assertIn("venv Python -m pip install", calls)
        self.assertIn("editor provisioned", calls)
        self.assertIn("navi cheats", calls)
        self.assertNotIn("brew upgrade", calls)
        self.assertNotIn("gh extension install", calls)

        for failed_step, code in [("EDITOR_STATUS", 13), ("NAVI_STATUS", 14)]:
            with self.subTest(failed_step=failed_step):
                self.env[failed_step] = str(code)
                self.trace.unlink()
                result = self.run_command(
                    shutil.which("zsh"), "-f", ROOT / "sw/bin/executable_sync_brews.sh", check=False,
                )
                self.assertEqual(result.returncode, code)
                self.assertIn("editor provisioned", self.trace.read_text())
                self.assertIn("navi cheats", self.trace.read_text())
                del self.env[failed_step]

    def test_repo_sync_preserves_local_work_and_ignores_hooks(self):
        parent = self.home / "work repos"
        parent.mkdir()
        upstream = self.home / "upstream"
        self.run_command("git", "init", "-q", "-b", "main", upstream)
        tracked = upstream / "tracked"
        tracked.write_text("original")
        self.run_command("git", "-C", upstream, "add", "tracked")
        self.run_command("git", "-C", upstream, "commit", "-qm", "initial")
        for name in ("clean", "dirty", "feature", "divergent"):
            self.run_command("git", "clone", "-q", upstream, parent / name)
        (parent / "dirty/local").write_text("keep")
        self.run_command("git", "-C", parent / "feature", "switch", "-qc", "topic")
        self.run_command("git", "-C", parent / "divergent", "commit", "-qm", "local", "--allow-empty")
        hook = parent / "clean/.git/hooks/post-merge"
        hook.write_text("#!/bin/sh\nprintf hook >> \"$TRACE\"\n")
        hook.chmod(0o755)
        tracked.write_text("updated")
        self.run_command("git", "-C", upstream, "commit", "-qam", "upstream")
        result = self.run_command("bash", ROOT / "sw/bin/executable_pull_all.sh", parent)
        self.assertIn("clean: updated", result.stdout)
        self.assertIn("divergent: skipped", result.stdout)
        self.assertEqual((parent / "clean/tracked").read_text(), "updated")
        for name in ("dirty", "feature", "divergent"):
            self.assertEqual((parent / name / "tracked").read_text(), "original")
        self.assertFalse(self.trace.exists())


if __name__ == "__main__":
    unittest.main(verbosity=2)
