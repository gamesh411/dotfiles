vim.opt.tabstop = 4
vim.opt.shiftwidth = 4
vim.opt.expandtab = true

vim.opt.ignorecase = true
vim.opt.smartcase = true
vim.opt.clipboard = "unnamedplus"

vim.opt.undofile = true
vim.opt.swapfile = false
vim.opt.updatetime = 250
vim.opt.timeoutlen = 400

-- Display, diagnostics and host UI belong to VS Code / Cursor when embedded
if vim.g.vscode then
  return
end

-- Oil replaces netrw; skip unused built-in plugins at startup.
vim.g.loaded_netrw = 1
vim.g.loaded_netrwPlugin = 1
vim.g.loaded_tutor_mode_plugin = 1

vim.opt.sessionoptions = { "buffers", "curdir", "folds", "help", "tabpages", "winsize" }

vim.opt.number = true
vim.opt.relativenumber = true
vim.opt.signcolumn = "yes"
vim.opt.cursorline = true

vim.opt.splitright = true
vim.opt.splitbelow = true
vim.opt.splitkeep = "screen"

vim.opt.inccommand = "split"
-- Default is "rg --vimgrep -uu"; dropping -uu keeps .gitignore respected.
vim.opt.grepprg = "rg --vimgrep"

vim.opt.winbar = "%=%m %f"
vim.opt.exrc = true
vim.opt.scrolloff = 8
vim.opt.mouse = ""

vim.diagnostic.config({
  virtual_text = { spacing = 4, prefix = "●" },
  signs = true,
  underline = true,
  update_in_insert = false,
  severity_sort = true,
})
