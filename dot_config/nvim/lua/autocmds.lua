local autocmd = vim.api.nvim_create_autocmd
local augroup = vim.api.nvim_create_augroup

-- auto-reload files changed on disk
autocmd({ "FocusGained", "BufEnter", "CursorHold" }, {
  group = augroup("AutoReload", {}),
  callback = function()
    if vim.fn.getcmdwintype() == "" then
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
    vim.hl.on_yank()
  end,
})

-- Host editor owns layout, sessions and plugin updates when embedded
if vim.g.vscode then
  return
end

-- autosave toggle
vim.api.nvim_create_user_command("AutoSaveToggle", function()
  local group = augroup("AutoSave", { clear = true })
  if vim.g.autosave_enabled then
    vim.g.autosave_enabled = false
    vim.notify("AutoSave disabled")
  else
    autocmd({ "TextChanged", "TextChangedI" }, {
      group = group,
      pattern = "*",
      callback = function()
        if vim.bo.modified and vim.bo.buftype == "" and vim.fn.expand("%") ~= "" then
          vim.cmd("silent! write")
        end
      end,
    })
    vim.g.autosave_enabled = true
    vim.notify("AutoSave enabled")
  end
end, {})
vim.keymap.set("n", "<leader>ua", "<cmd>AutoSaveToggle<cr>", { desc = "Toggle autosave" })

-- resize splits on window resize
autocmd("VimResized", {
  group = augroup("ResizeSplits", {}),
  callback = function()
    vim.cmd("tabdo wincmd =")
  end,
})

-- go to last cursor position when opening file
autocmd("BufReadPost", {
  group = augroup("LastPosition", {}),
  callback = function(ev)
    local mark = vim.api.nvim_buf_get_mark(ev.buf, '"')
    local lcount = vim.api.nvim_buf_line_count(ev.buf)
    if mark[1] > 0 and mark[1] <= lcount then
      pcall(vim.api.nvim_win_set_cursor, 0, mark)
    end
  end,
})

-- auto-save session on exit (per directory, skip / and $HOME)
autocmd("VimLeavePre", {
  group = augroup("AutoSession", {}),
  callback = function()
    require("session").save({ silent = true })
  end,
})

-- restore <CR> in quickfix/loclist (overridden globally by leap.nvim)
autocmd("FileType", {
  group = augroup("QfEnter", {}),
  pattern = "qf",
  callback = function()
    vim.keymap.set("n", "<CR>", "<CR>", { buffer = true, desc = "Quickfix jump" })
  end,
})

-- vim.pack.update() opens a review buffer; :write applies the updates, and the
-- PackChanged hook in plugins/init.lua rebuilds native parts.
vim.api.nvim_create_user_command("PlugUpdate", function()
  vim.pack.update()
end, { desc = "Update all plugins" })

-- reenter insert mode for terminal buffers
vim.api.nvim_create_autocmd("BufEnter", {
  group = augroup("TerminalEnterInsert", {}),
  callback = function()
      if vim.o.buftype == 'terminal' then
          vim.cmd 'startinsert!'
      end
  end,
})

-- switch to the current Oil dir
vim.api.nvim_create_autocmd('FileType', {
    group = augroup("OilAutoChdir", {}),
    pattern = 'oil',
    callback = function()
        vim.cmd.lchdir(require('oil').get_current_dir())
    end
})
