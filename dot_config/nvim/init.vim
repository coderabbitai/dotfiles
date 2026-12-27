set runtimepath^=~/.vim runtimepath+=~/.vim/after
let &packpath=&runtimepath

" Prefer the dedicated provider installed by workstation setup. Preserve an explicit override.
let s:data_home = empty($XDG_DATA_HOME) ? expand('~/.local/share') : $XDG_DATA_HOME
let s:python_provider = s:data_home . '/coderabbit-dotfiles/neovim-python/bin/python'
if !exists('g:python3_host_prog') && executable(s:python_provider)
  let g:python3_host_prog = s:python_provider
endif

" Note: Plugins are listed in ~/.vimrc
source ~/.vimrc
if !exists('g:plugs') || get(g:, 'dotfiles_provision_editor', 0)
  finish
endif

lua << EOF

local has_devicons, devicons = pcall(require, 'nvim-web-devicons')
if has_devicons then
  devicons.setup {
    color_icons = true;
    default = true;
    strict = true;
  }
end

-- Use parsers already installed by Neovim or via :TSInstall.
local treesitter = vim.api.nvim_create_augroup('DotfilesTreesitter', { clear = true })
vim.api.nvim_create_autocmd('FileType', {
  group = treesitter,
  callback = function(event)
    if event.match == 'yaml' then
      return
    end
    local lang = vim.treesitter.language.get_lang(event.match)
    if lang and vim.treesitter.language.add(lang) then
      vim.treesitter.start(event.buf, lang)
    end
  end,
})

local has_telescope, telescope = pcall(require, 'telescope')
if has_telescope then
  -- The optional native sorter may be unbuilt after an interrupted install.
  pcall(telescope.load_extension, 'fzf')
end

local has_bufferline, bufferline = pcall(require, 'bufferline')
if has_bufferline then
  bufferline.setup {
    options = {
        mode = "tabs",
        diagnostics = "coc",
        buffer_close_icon = "󰅙",
        modified_icon = "",
        close_icon = "󰅙",
        left_trunc_marker = "",
        right_trunc_marker = "",
        offsets = {
          {filetype = "coc-explorer", text = "File Explorer", text_align = "center"},
          {filetype = "coctree", text = "Tree", text_align = "center"},
          {filetype = "Mundo", text = "Mundo", text_align = "center"},
          {filetype = "MundoDiff", text = "Mundo", text_align = "center"}
        },
        color_icons = true,
        separator_style = "slant",
        hover = {
              enabled = true,
              delay = 100,
              reveal = {'close'}
            },
    }
  }
end


local has_notify, notify_plugin = pcall(require, 'notify')
local config = {
        background_colour = "NotifyBackground",
        fps = 30,
        icons = {
          DEBUG = "",
          ERROR = "",
          INFO = "",
          TRACE = "✎",
          WARN = ""
        },
        level = "info",
        minimum_width = 25,
        render = "minimal",
        stages = "fade_in_slide_out",
        timeout = 1000,
        top_down = true
      }
if has_notify then
  notify_plugin.setup(config)
  vim.notify = notify_plugin
  if has_telescope then
    pcall(telescope.load_extension, 'notify')
  end
end

local function editor_notify(message, level, options)
  return vim.notify(message, vim.log.levels[level:upper()], options)
end

local coc_status_record

function coc_status_notify(msg, level)
  -- if message contains cSpell then return
  if string.find(msg, "cSpell") then
    return
  end
  local notify_opts = { title = "LSP Status", timeout = 500, hide_from_history = true, on_close = reset_coc_status_record, icon = "" }
  if coc_status_record then
    notify_opts["replace"] = coc_status_record.id
    notify_opts["hide_from_history"] = true
  end
  coc_status_record = editor_notify(msg, level, notify_opts)
end

function reset_coc_status_record(window)
  coc_status_record = nil
end

local coc_diag_record

function coc_diag_notify(msg, level)
  local notify_opts = { title = "LSP Diagnostics", timeout = 500, on_close = reset_coc_diag_record, icon = "" }
  if coc_diag_record then
    notify_opts["replace"] = coc_diag_record.id
    notify_opts["hide_from_history"] = true
  end
  coc_diag_record = editor_notify(msg, level, notify_opts)
end

function reset_coc_diag_record(window)
  coc_diag_record = nil
end

function notify(title, msg, level)
  local notify_opts = { title = title, timeout = 500, icon = "!" }
  editor_notify(msg, level, notify_opts)
end

function notify_job(command, opts)
  local output = ""
  local notification
  local notify = function(msg, level, time)
    local notify_opts = vim.tbl_extend(
      "keep",
      opts or {},
      { title = table.concat(command, " "),
        icon = "",
        timeout = time, 
        replace = notification,
        hide_from_history = true,
      }
    )
    notification = editor_notify(msg, level, notify_opts)
  end
  local on_data = function(_, data)
    output = output .. table.concat(data, "\n")
    -- remove all lines from output except the last 30 and save those to output
    local lines = vim.split(output, "\n")
    local num_lines = vim.fn.len(lines)
    if num_lines > 30 then
      local start_idx = num_lines - 30 + 1
      local end_idx = num_lines
      output = table.concat(lines, "\n", start_idx, end_idx)
    end
    notify(output, "info", false)
  end

    -- Prepare the command to run with Bash
  local command_str = table.concat(command, " ")
  local bash_command = {"bash", "--norc", "--noprofile", "-c", command_str}

  vim.fn.jobstart(bash_command, {
    on_stdout = on_data,
    on_stderr = on_data,
    on_exit = function(_, code)
      if #output == 0 then
        notify("No output of command, exit code: " .. code, "warn", 1000)
      elseif code ~= 0 then
        notify(output, "error", 5000)
      else
        notify(output, "info", 2000)
      end
    end,
  })
end

local octo_path = vim.api.nvim_get_runtime_file('lua/octo/init.lua', false)
if #octo_path > 0 and vim.fn.executable('gh') == 1 then
  local function load_octo()
    local octo = require('octo')
    octo.setup()
    return octo
  end
  vim.api.nvim_create_user_command('Octo', function(opts)
    vim.api.nvim_del_user_command('Octo')
    load_octo()
    if vim.fn.exists(':Octo') ~= 2 then return end
    local command = { cmd = 'Octo', args = opts.fargs }
    if opts.range > 0 then command.range = { opts.line1, opts.line2 } end
    vim.api.nvim_cmd(command, {})
  end, {
    nargs = '*',
    range = true,
    complete = function(...)
      vim.api.nvim_del_user_command('Octo')
      load_octo()
      return require('octo.completion').octo_command_complete(...)
    end,
  })
  vim.api.nvim_create_autocmd('BufReadCmd', {
    pattern = 'octo://*',
    once = true,
    callback = function(event)
      if not package.loaded.octo then
        load_octo().load_buffer({ bufnr = event.buf })
      end
    end,
  })
end

local has_retirement, retirement = pcall(require, 'early-retirement')
if has_retirement then
  retirement.setup({
    retirementAgeMins = 120,
    notificationOnAutoClose = true,
  })
end

function input_args(args, arg_values, callback, cmd)
  if #args == 0 then
    vim.call(callback, cmd, arg_values)
    return
  end
  local arg_name, required = unpack(args[1])
  vim.ui.input({prompt = arg_name .. ': '}, function(input_value)
    -- cancel on escape
    if input_value == nil then
      notify("󰌌 Input", "Command cancelled.", "warn")
      return
    elseif input_value ~= '' then
      table.insert(arg_values, input_value)
      input_args({unpack(args, 2)}, arg_values, callback, cmd)
    elseif required then
      notify("󰌌 Input", "Required argument " .. arg_name .. " is missing.", "error")
    else
      input_args({unpack(args, 2)}, arg_values, callback, cmd)
    end
  end)
end

function select_choice(choices, callback)
  vim.ui.select(choices, {}, function(selected_choice, choice_idx)
    if selected_choice == nil then
      notify("󰄴 Selection", "Command cancelled.", "warn")
      return
    else
      vim.call(callback, selected_choice)
    end
  end)
end

function select_buffer_or_cancel(callback, cmd)
  local visual_mode = vim.fn.visualmode()
  if visual_mode ~= 'V' and visual_mode ~= '' then 
    vim.ui.select({"Yes", "No"}, {
      prompt = "No visual selection, run on whole buffer?"
    }, function(choice, choice_idx)
      if choice == "Yes" then
        vim.cmd("normal! ggVG")
        vim.cmd("normal! <esc>")
        vim.call(callback, cmd)
      end
    end)
  else
    vim.call(callback, cmd)
  end
end

local has_codegpt, CodeGPTModule
if vim.env.OPENAI_API_KEY then
  has_codegpt, CodeGPTModule = pcall(require, 'codegpt')
end
if has_codegpt then
  require("codegpt.config")

  -- until the plugin integrates with tiktoken
  -- assume 1 token = 4 characters of text
  -- as a rule of thumb
  local heavy_llm_config = {
    model = "gpt-5.1",
    max_tokens = 272000,
    max_output_tokens = 128000,
  }

  local heavy_llm_commands = {
    "completion",
    "code_edit",
    "debug",
    "opt",
    "tests",
    "chat",
  }

  local light_llm_config = {
    model = "gpt-5-mini",
    max_tokens = 272000,
    max_output_tokens = 128000,
  }

  local light_llm_commands = {
    "explain",
    "question",
    "doc",
  }
  
  local override_config = vim.g["codegpt_commands_defaults"]

  for _, command in ipairs(heavy_llm_commands) do
    -- and merge it with gpt-4-config
    override_config[command] = vim.tbl_extend("force", vim.g.codegpt_commands_defaults[command], heavy_llm_config)
  end

  for _, command in ipairs(light_llm_commands) do
    -- and merge it with gpt-3.5-config
    override_config[command] = vim.tbl_extend("force", vim.g.codegpt_commands_defaults[command], light_llm_config)
  end

  vim.g["codegpt_commands_defaults"] = override_config

  vim.g["codegpt_commands"] = {
    ["refactor"] = {
      user_message_template = "I have the following {{language}} code: ```{{filetype}}\n{{text_selection}}```\nRefactor the above code to reduce it's complexity and improve maintainability and code reuse. Add new methods if needed to improve modularity. Only return the code snippet. {{language_instructions}}",
      callback_type = "replace_lines",
      model = heavy_llm_config.model,
      max_tokens = heavy_llm_config.max_tokens,
      max_output_tokens = heavy_llm_config.max_output_tokens,
    },
    ["simplify"] = {
      user_message_template = "I have the following {{language}} code: ```{{filetype}}\n{{text_selection}}```\nSimplify the above code to reduce it's complexity by reducing repetition, excessive branching, logic etc. Only return the code snippet. {{language_instructions}}",
      callback_type = "replace_lines",
      model = heavy_llm_config.model,
      max_tokens = heavy_llm_config.max_tokens,
      max_output_tokens = heavy_llm_config.max_output_tokens,
    },
    ["grammar"] = {
      user_message_template = "I have the following {{language}} text: ```{{filetype}}\n{{text_selection}}```\nFix typos, grammatical errors and improve prose. Only return the text snippet. {{language_instructions}}",
      callback_type = "replace_lines",
    },
    ["fix"] = {
      user_message_template = "I have the following {{language}} code: ```{{filetype}}\n{{text_selection}}```\nAutomatically check for potential issues in the code and fix them. Only return the code snippet. {{language_instructions}}",
      callback_type = "replace_lines",
      model = heavy_llm_config.model,
      max_tokens = heavy_llm_config.max_tokens,
      max_output_tokens = heavy_llm_config.max_output_tokens,
    }
  }

  local chatgpt_diag_record
  local timer = (vim.uv or vim.loop).new_timer()
  local timer_counter = 0

  local function reset_chatgpt_diag_record()
    timer:stop()
    timer_counter = 0
    chatgpt_diag_record = nil
  end

  vim.g["codegpt_hooks"] = {
    request_started = function()
      local notify_opts = { title = "ChatGPT", timeout = 2000, on_close = reset_chatgpt_diag_record, icon = "ﮧ" }
      if chatgpt_diag_record then
        notify_opts["replace"] = chatgpt_diag_record.id
        notify_opts["hide_from_history"] = true
      end
      local msg = "Requesting"
      chatgpt_diag_record = editor_notify(msg, "info", notify_opts)
      if not timer:is_active() then
        -- start a timer to update the notification every 100ms
        timer:start(100, 100, vim.schedule_wrap(function()
          if chatgpt_diag_record then
            notify_opts["replace"] = chatgpt_diag_record.id
            notify_opts["hide_from_history"] = true
          end
          local msg = "Please wait"
          local time_elapsed = timer_counter * 0.1
          msg = msg .. " | " .. time_elapsed .. "s"
          local status = CodeGPTModule.get_status()
          if status ~= "" then
            msg = msg .. " | " .. status
          end
          chatgpt_diag_record = editor_notify(msg, "info", notify_opts)
          if timer_counter == 3600 then
            reset_chatgpt_diag_record()
          end
          timer_counter = timer_counter + 1
        end))
      end
    end,
    request_finished = vim.schedule_wrap(function()
      local notify_opts = { title = "ChatGPT", timeout = 1000, icon = "ﮧ" }
      editor_notify("Request finished", "info", notify_opts)
      reset_chatgpt_diag_record()
    end)
  }

  vim.g["codegpt_popup_type"] = "horizontal"
end

local has_gitsigns, gitsigns = pcall(require, 'gitsigns')
if has_gitsigns then
  gitsigns.setup({
    current_line_blame = true,
    current_line_blame_opts = { delay = 70 },
    current_line_blame_formatter = '<author> | <author_time:%R> | <summary>',
    current_line_blame_formatter_nc = 'Not yet committed',
  })
  vim.api.nvim_set_hl(0, 'GitSignsCurrentLineBlame', { default = true, link = 'Comment' })
  vim.api.nvim_create_user_command('EnableBlameLine', function() gitsigns.toggle_current_line_blame(true) end, {})
  vim.api.nvim_create_user_command('DisableBlameLine', function() gitsigns.toggle_current_line_blame(false) end, {})
  vim.api.nvim_create_user_command('ToggleBlameLine', function() gitsigns.toggle_current_line_blame() end, {})
  vim.api.nvim_create_user_command('SingleBlameLine', function() gitsigns.blame_line() end, {})
end

local has_hlslens, hlslens = pcall(require, 'hlslens')
if has_hlslens then
  hlslens.setup({
    calm_down = true,
  })
  local kopts = {noremap = true, silent = true}

  vim.api.nvim_set_keymap('n', 'n',
      [[<Cmd>execute('normal! ' . v:count1 . 'n')<CR><Cmd>lua require('hlslens').start()<CR>]],
      kopts)
  vim.api.nvim_set_keymap('n', 'N',
      [[<Cmd>execute('normal! ' . v:count1 . 'N')<CR><Cmd>lua require('hlslens').start()<CR>]],
      kopts)
  vim.api.nvim_set_keymap('n', '*', [[*<Cmd>lua require('hlslens').start()<CR>]], kopts)
  vim.api.nvim_set_keymap('n', '#', [[#<Cmd>lua require('hlslens').start()<CR>]], kopts)
  vim.api.nvim_set_keymap('n', 'g*', [[g*<Cmd>lua require('hlslens').start()<CR>]], kopts)
  vim.api.nvim_set_keymap('n', 'g#', [[g#<Cmd>lua require('hlslens').start()<CR>]], kopts)
end
vim.keymap.set('n', '<Leader>l', '<Cmd>noh<CR>', { silent = true })

function _G.symbol_line()
  local curwin = vim.g.statusline_winid or 0
  local curbuf = vim.api.nvim_win_get_buf(curwin)
  local ok, line = pcall(vim.api.nvim_buf_get_var, curbuf, 'coc_symbol_line')
  return ok and line or ''
end

vim.o.winbar = '%!v:lua.symbol_line()'

-- The previously installed v1 snapshot warns about the main branch transition.
-- Fresh installations use the pinned v1 release.
vim.g.scrollbar_v2_notice = false
local has_scrollbar, scrollbar = pcall(require, 'scrollbar')
if has_scrollbar then
  scrollbar.setup({
    handle = {
        text = " ",
        blend = 0, -- Integer between 0 and 100. 0 for fully opaque and 100 to full transparent. Defaults to 30.
        color = nil,
        color_nr = nil, -- cterm
        highlight = "Visual",
        hide_if_all_visible = true, -- Hides handle if all lines are visible
    },
    excluded_filetypes = {
        "prompt",
        "TelescopePrompt",
        "noice",
        "coc-explorer",
    },
    handlers = {
        cursor = true,
        diagnostic = true,
        gitsigns = false,
        handle = true,
        search = true,
    },
  })
end

local has_tmux_manager, tmux_manager = pcall(require, 'tmux-awesome-manager')
if has_tmux_manager then
  tmux_manager.setup({
    per_project_commands = { -- Configure your per project servers with
        aperture = { { cmd = 'make generate-config-markdown', name = 'Make' } },
    },
    session_name = 'Neovim Terminals',
    use_icon = true, -- use prefix icon
    icon = ' ', -- Prefix icon to use
    project_open_as = 'separated_session', -- Open per_project_commands as.  Default: separated_session
    default_size = '30%', -- on panes, the default size
    open_new_as = 'pane' -- open new command as.  options: pane, window, separated_session.
  })

  tmux = tmux_manager

  vim.keymap.set('v', 'l', tmux.send_text_to, {}) -- Send text to a open terminal?
  vim.keymap.set('n', 'lo', tmux.switch_orientation, {}) -- Open new panes as vertical / horizontal?
  vim.keymap.set('n', 'lp', tmux.switch_open_as, {}) -- Open new terminals as panes or windows?
  vim.keymap.set('n', 'lk', tmux.kill_all_terms, {}) -- Kill all open terms.
  vim.keymap.set('n', 'l!', tmux.run_project_terms, {}) -- Run the per project commands
  vim.keymap.set('n', 'lf', function() vim.cmd(":Telescope tmux-awesome-manager list_terms") end, {}) -- List all terminals
  vim.keymap.set('n', 'll', function() vim.cmd(":Telescope tmux-awesome-manager list_open_terms") end, {}) -- List open terminals

  tmux_term = require('tmux-awesome-manager.src.term')
end

EOF

autocmd FileType octo inoremap<buffer><silent> @ @<C-x><C-o>
autocmd FileType octo inoremap<buffer><silent> # #<C-x><C-o>

function! s:DiagnosticNotify() abort
  let l:info = get(b:, 'coc_diagnostic_info', {})
  if empty(l:info) | return '' | endif
  let l:msgs = []
  let l:level = 'info'
   if get(l:info, 'warning', 0)
    let l:level = 'warn'
  endif
  if get(l:info, 'error', 0)
    let l:level = 'error'
  endif
 
  if get(l:info, 'error', 0)
    call add(l:msgs, ' Errors: ' . l:info['error'])
  endif
  if get(l:info, 'warning', 0)
    call add(l:msgs, ' Warnings: ' . l:info['warning'])
  endif
  if get(l:info, 'information', 0)
    call add(l:msgs, '󰋼 Infos: ' . l:info['information'])
  endif
  if get(l:info, 'hint', 0)
    call add(l:msgs, ' Hints: ' . l:info['hint'])
  endif
  let l:msg = join(l:msgs, "\n")
  if empty(l:msg) | let l:msg = ' All OK' | endif
  call v:lua.coc_diag_notify(l:msg, l:level)
endfunction

function! s:StatusNotify() abort
  let l:status = get(g:, 'coc_status', '')
  let l:level = 'info'
  if empty(l:status) | return '' | endif
  call v:lua.coc_status_notify(l:status, l:level)
endfunction

function! s:InitCoc() abort
  " load overrides
  runtime! autoload/coc/ui.vim
endfunction

" notifications
autocmd User CocNvimInit call s:InitCoc()
autocmd User CocDiagnosticChange call s:DiagnosticNotify()
autocmd User CocStatusChange call s:StatusNotify()

command CocRename call CocActionAsync('rename', function('NotifyCocResponse'))

function! NotifyCocResponse(error, response) abort
  " print the values of error and response if they exist
  let l:msg = ''
  let l:level = 'info'
  if a:error
    let l:level = 'error'
    let l:msg = 'Error: '.a:error.'\nResponse: '.a:response
  endif
  if l:msg == ''
    let l:msg = ' Done!'
  endif
  call v:lua.notify('LSP Response', l:msg, l:level)
endfunction


command! -complete=shellcmd -nargs=+ Sh call s:RunSh(<q-args>)
function! s:RunSh(cmdline)
  echo a:cmdline
  let expanded_cmdline = a:cmdline
  let cmd = []
  for part in split(a:cmdline, ' ')
     if part[0] =~ '\v[%#<]'
        let part = fnameescape(expand(part))
     endif
     call add(cmd, part)
  endfor
  call v:lua.notify_job(cmd)
endfunction

" Vim function that detects local Makefile and its targets
" and asks the user which target to execute
function! SelectMakeTarget()
  " Check if Makefile exists in the current directory
  if !filereadable("Makefile")
    echo "No Makefile found in the current directory"
    return
  endif

  " Extract targets from the Makefile
let l:makefile_lines = readfile("Makefile")
let l:targets = []
for l:line in l:makefile_lines
  " Match lines that have a target name followed by a colon, but ignore those that start with a comment, include a variable assignment, contain a wildcard, .PHONY or a variable
  if l:line =~ '^\s*\([^#:=*$@%]\+\s*:\)\@=' && l:line !~ '^\s*\w\+\s*[:?+]?=\|^\s*\w\+\s*:=\|^\s*#' && l:line !~ '^\s*\.PHONY'
    " Extract the target name without leading/trailing spaces
    let l:target = matchstr(l:line, '^\s*\zs[^#:=\s]\+\ze\s*:')
    " Skip empty entries
    if !empty(l:target)
      call add(l:targets, l:target)
    endif
  endif
endfor

  " Select target using inputlist() in vim or select_choice() in nvim
  if has('nvim')
    call luaeval('select_choice(_A.targets, "ExecuteMakeTarget")', {'targets': l:targets})
  else
    let l:choice = inputlist(map(copy(l:targets), 'v:key + 1 . ". " . v:val'))
    if l:choice >= 1 && l:choice <= len(l:targets)
      call ExecuteMakeTarget(l:targets[l:choice - 1])
    endif
  endif
endfunction

function! ExecuteMakeTarget(target)
  " Execute the selected target using luaeval and tmux
  let l:done = '\n\nDone!'
  call luaeval('tmux.execute_command({ cmd = "(make ' . a:target . ' && echo; echo; echo Done) || (echo; echo; echo Failed)", name = "Make", use_cwd = true })')
endfunction


" Tree sitter based folding
"set foldmethod=expr
"set foldexpr=nvim_treesitter#foldexpr()
