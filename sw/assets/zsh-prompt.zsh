# Load the correction command on first use. The generated function owns all
# subsequent invocations, including its argument and history handling.
function _dotfiles_define_correction_command() {
  function fuck() {
    local loader=${functions[fuck]} definition
    definition=$(command thefuck --alias) || return
    eval "$definition" || return
    [[ ${functions[fuck]} != "$loader" ]] || return 1
    fuck "$@"
  }
}

# Yazpt calls compinit -u when sourced. This theme only needs compdef for
# its preset commands. Let Zinit record that request for the audited compinit.
function _dotfiles_load_yazpt() {
  local theme=$1 previous_compinit=${functions[compinit]-}
  function compinit() { return 0; }
  {
    source "$theme"
  } always {
    if [[ -n "$previous_compinit" ]]; then
      functions[compinit]=$previous_compinit
    else
      unfunction compinit
    fi
  }
}

# Keep Yazpt's formatter and Git semantics. Only the default layout is
# redrawn asynchronously, since custom segments may have side effects.
function _dotfiles_can_draw_async_git() {
  [[ ${ZSH_ASYNC_GIT_PROMPT:-true} == true && ! -o prompt_subst && -o zle &&
     "$YAZPT_LAYOUT" == "$_dotfiles_prompt_layout" &&
     ( -z "$YAZPT_RLAYOUT" || "$YAZPT_RLAYOUT" == '<exectime>' ) &&
     "${YAZPT_VCS_ORDER[*]}" == git ]]
}

function _dotfiles_enable_async_git_prompt() {
  (( $+functions[@yazpt_segment_git] && $+functions[@yazpt_segment_exit] &&
     ! $+functions[_dotfiles_yazpt_git] )) || return 0
  functions[_dotfiles_yazpt_git]=${functions[@yazpt_segment_git]}
  functions[@yazpt_segment_git]=${functions[_dotfiles_prompt_git_segment]}
  functions[_dotfiles_yazpt_exit]=${functions[@yazpt_segment_exit]}
  functions[@yazpt_segment_exit]=${functions[_dotfiles_prompt_exit_segment]}
}

# Yazpt can consume a one-shot error suppression when it renders the prompt.
function _dotfiles_prompt_exit_segment() {
  if [[ ${_dotfiles_prompt_redraw:-} == true ]]; then
    yazpt_state[exit]=$_dotfiles_prompt_exit_display
  else
    _dotfiles_yazpt_exit
    _dotfiles_prompt_exit_display=$yazpt_state[exit]
  fi
}

function _dotfiles_prompt_git_segment() {
  if ! _dotfiles_can_draw_async_git; then
    _dotfiles_yazpt_git
    return
  fi

  if [[ ${_dotfiles_prompt_redraw:-} != true ]]; then
    _dotfiles_prompt_exit=$yazpt_state[exit_code]
    if [[ "$_dotfiles_git_pwd" != "$PWD" ]]; then
      _dotfiles_git_pwd=$PWD
      _dotfiles_git_status=''
    fi
    if [[ -n "$_dotfiles_git_fd" ]]; then
      _dotfiles_git_refresh=true
    else
      _dotfiles_start_git_prompt || {
        _dotfiles_yazpt_git
        return
      }
    fi
  fi
  yazpt_state[git]=$_dotfiles_git_status
}

function _dotfiles_start_git_prompt() {
  _dotfiles_git_workdir=$PWD
  _dotfiles_git_refresh=false
  exec {_dotfiles_git_fd}< <(
    local -A yazpt_state=()
    export GIT_OPTIONAL_LOCKS=0
    _dotfiles_yazpt_git
    print -rn -- "$yazpt_state[git]"$'\0'
  ) || return
  if ! zle -F "$_dotfiles_git_fd" _dotfiles_git_prompt_ready; then
    exec {_dotfiles_git_fd}<&-
    unset _dotfiles_git_fd
    return 1
  fi
}

function _dotfiles_git_prompt_ready() {
  local fd=$1 result
  zle -F "$fd"
  IFS= read -r -d '' -u "$fd" result
  local read_status=$?
  exec {fd}<&-
  unset _dotfiles_git_fd

  _dotfiles_can_draw_async_git || return 0
  if (( read_status == 0 )) && [[ "$_dotfiles_git_workdir" == "$PWD" &&
      "$result" != "$_dotfiles_git_status" ]]; then
    _dotfiles_git_status=$result
    local _dotfiles_prompt_redraw=true
    local -A yazpt_state=(exit_code "$_dotfiles_prompt_exit")
    .yazpt_parse_layout "$YAZPT_LAYOUT" PS1
    zle reset-prompt
  fi
  if [[ "$_dotfiles_git_refresh" == true ]]; then
    _dotfiles_start_git_prompt
  fi
}
