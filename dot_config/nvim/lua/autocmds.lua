local autocmd = vim.api.nvim_create_autocmd
local augroup = vim.api.nvim_create_augroup

-- auto-reload files changed on disk
autocmd({ "FocusGained", "BufEnter", "CursorHold" }, {
  group = augroup("AutoReload", {}),
  callback = function(ev)
    if vim.fn.getcmdwintype() == "" and vim.bo[ev.buf].buftype == "" and vim.api.nvim_buf_get_name(ev.buf) ~= "" then
      vim.cmd("checktime")
    end
  end,
})
autocmd("FileChangedShellPost", {
  group = augroup("AutoReloadNotify", {}),
  callback = function()
    vim.notify("File changed on disk. Reloaded.", vim.log.levels.INFO)
  end,
})

-- highlight on yank (works in both hosts)
autocmd("TextYankPost", {
  group = augroup("YankHighlight", {}),
  callback = function()
    vim.hl.hl_op()
  end,
})

-- Host editor owns layout, sessions and plugin updates when embedded
if vim.g.vscode then
  return
end

local autosave_failed_tick = {}

local function save_buf_if_writable(buf)
  if
    vim.api.nvim_buf_is_valid(buf)
    and vim.bo[buf].modified
    and not vim.bo[buf].readonly
    and vim.bo[buf].modifiable
    and vim.bo[buf].buftype == ""
    and vim.api.nvim_buf_get_name(buf) ~= ""
  then
    local tick = vim.api.nvim_buf_get_changedtick(buf)
    local ok, err = vim.api.nvim_buf_call(buf, function()
      return pcall(vim.cmd, "silent update")
    end)
    if ok then
      autosave_failed_tick[buf] = nil
    elseif autosave_failed_tick[buf] ~= tick then
      autosave_failed_tick[buf] = tick
      local name = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(buf), ":~:.")
      vim.notify(("AutoSave failed for %s: %s"):format(name, tostring(err)), vim.log.levels.WARN)
    end
  end
end

-- autosave on InsertLeave / FocusLost (toggle with <leader>ua)
local function set_autosave(enable)
  local group = augroup("AutoSave", { clear = true })
  vim.g.autosave_enabled = enable
  if enable then
    autocmd("InsertLeave", {
      group = group,
      pattern = "*",
      callback = function(ev)
        save_buf_if_writable(ev.buf)
      end,
    })
    autocmd("FocusLost", {
      group = group,
      pattern = "*",
      callback = function()
        for _, buf in ipairs(vim.api.nvim_list_bufs()) do
          if vim.api.nvim_buf_is_loaded(buf) then
            save_buf_if_writable(buf)
          end
        end
      end,
    })
  end
end

set_autosave(vim.g.autosave_enabled ~= false)

vim.api.nvim_create_user_command("AutoSaveToggle", function()
  set_autosave(not vim.g.autosave_enabled)
  vim.notify(vim.g.autosave_enabled and "AutoSave enabled" or "AutoSave disabled")
end, {})
vim.keymap.set("n", "<leader>ua", "<cmd>AutoSaveToggle<cr>", { desc = "Toggle autosave" })

-- resize splits on window resize without switching away from the active tab
autocmd("VimResized", {
  group = augroup("ResizeSplits", {}),
  callback = function()
    local cur_tab = vim.api.nvim_get_current_tabpage()
    vim.cmd("tabdo wincmd =")
    if vim.api.nvim_tabpage_is_valid(cur_tab) then
      vim.api.nvim_set_current_tabpage(cur_tab)
    end
  end,
})

local LAST_POS_IGNORE_FT = {
  gitcommit = true,
  gitrebase = true,
  svn = true,
  hgcommit = true,
}

-- go to last cursor position when opening file
autocmd("BufReadPost", {
  group = augroup("LastPosition", {}),
  callback = function(ev)
    if vim.bo[ev.buf].buftype ~= "" or LAST_POS_IGNORE_FT[vim.bo[ev.buf].filetype] then
      return
    end
    local mark = vim.api.nvim_buf_get_mark(ev.buf, '"')
    local lcount = vim.api.nvim_buf_line_count(ev.buf)
    if mark[1] > 0 and mark[1] <= lcount then
      pcall(vim.api.nvim_win_set_cursor, 0, mark)
    end
  end,
})

-- auto-save session on exit (per directory, skip / and $HOME and ephemeral buffers)
autocmd("VimLeavePre", {
  group = augroup("AutoSession", {}),
  callback = function()
    require("session").save({ silent = true })
  end,
})

-- restore <CR> in quickfix/loclist and command-line windows (overridden globally by leap.nvim)
autocmd("FileType", {
  group = augroup("QfEnter", {}),
  pattern = "qf",
  callback = function()
    vim.keymap.set("n", "<CR>", "<CR>", { buffer = true, desc = "Quickfix jump" })
  end,
})
autocmd("CmdwinEnter", {
  group = augroup("CmdwinEnterCr", {}),
  callback = function()
    vim.keymap.set("n", "<CR>", "<CR>", { buffer = true, desc = "Execute command-line window entry" })
  end,
})

-- vim.pack.update() opens a review buffer; :write applies the updates, and the
-- PackChanged hook in plugins/init.lua rebuilds native parts.
vim.api.nvim_create_user_command("PlugUpdate", function()
  vim.pack.update()
end, { desc = "Update all plugins" })

-- reenter insert mode for interactive terminals (skip exited jobs and run.lua output splits)
autocmd("BufEnter", {
  group = augroup("TerminalEnterInsert", {}),
  callback = function(ev)
    if vim.bo[ev.buf].buftype ~= "terminal" or vim.b[ev.buf].run_output then
      return
    end
    local chan = vim.bo[ev.buf].channel
    if chan and chan > 0 and vim.fn.jobwait({ chan }, 0)[1] == -1 then
      vim.cmd("startinsert!")
    end
  end,
})

-- switch to the current Oil dir
autocmd("FileType", {
  group = augroup("OilAutoChdir", {}),
  pattern = "oil",
  callback = function()
    local dir = require("oil").get_current_dir()
    if dir then
      vim.cmd.lchdir(dir)
    end
  end,
})
