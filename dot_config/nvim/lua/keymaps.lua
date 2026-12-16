local map = vim.keymap.set

-- Editing motions that work in both standalone Neovim and vscode-neovim
map("v", "K", ":m '<-2<cr>gv=gv", { silent = true, desc = "Move selection up" })
map("v", "J", ":m '>+1<cr>gv=gv", { silent = true, desc = "Move selection down" })
map("x", "H", function()
  require("move").horizontal(-1)
end, { silent = true, desc = "Move selection left" })
map("x", "L", function()
  require("move").horizontal(1)
end, { silent = true, desc = "Move selection right" })

map("n", "gf", "gF", { desc = "Go to File with source location" })

map("n", "<C-d>", "<C-d>zz", { desc = "Scroll down (centered)" })
map("n", "<C-u>", "<C-u>zz", { desc = "Scroll up (centered)" })
map("n", "n", "nzzzv", { desc = "Next match (centered)" })
map("n", "N", "Nzzzv", { desc = "Prev match (centered)" })

map("x", "<leader>p", [["_dP]], { desc = "Paste (keep register)" })

map({ "n", "v" }, "<leader>y", [["+y]], { desc = "Yank to clipboard" })
map("n", "<leader>Y", [["+Y]], { desc = "Yank line to clipboard" })

map("n", "<Esc>", "<cmd>nohlsearch<cr>", { desc = "Clear search highlight" })

map({ "n", "v" }, ";", ":", { desc = "Command mode" })

map("i", "<S-BS>", "<BS>", { desc = "Backspace (ignore stray Shift)" })

map("n", "<leader>w", "<cmd>update<cr>", { desc = "Save" })
map({ "n", "i" }, "<C-s>", "<cmd>w<cr>", { desc = "Save" })
map("x", "<C-s>", "<Esc><cmd>w<cr>", { desc = "Save" })
map({ "n", "i" }, "<D-s>", "<cmd>w<cr>", { desc = "Save" })

-- Window / terminal / session / buffer UI is owned by the host editor
if vim.g.vscode then
  return
end

map("n", "<C-h>", "<C-w>h", { desc = "Window left" })
map("n", "<C-j>", "<C-w>j", { desc = "Window down" })
map("n", "<C-k>", "<C-w>k", { desc = "Window up" })
map("n", "<C-l>", "<C-w>l", { desc = "Window right" })

map("n", "<C-S-k>", "<cmd>resize +3<cr>", { desc = "Resize up" })
map("n", "<C-S-j>", "<cmd>resize -3<cr>", { desc = "Resize down" })
map("n", "<C-S-h>", "<cmd>vertical resize -3<cr>", { desc = "Resize left" })
map("n", "<C-S-l>", "<cmd>vertical resize +3<cr>", { desc = "Resize right" })

map("n", "<leader>bd", "<cmd>bdelete<cr>", { desc = "Delete buffer" })

map("n", "<leader>tv", "<cmd>vsplit | terminal<cr>", { desc = "Terminal (vertical)" })
map("n", "<leader>th", "<cmd>split | terminal<cr>", { desc = "Terminal (horizontal)" })
map("t", "<Esc><Esc>", "<C-\\><C-n>", { desc = "Exit terminal mode" })
map("t", "<C-h>", "<cmd>wincmd h<cr>", { desc = "Window left" })
map("t", "<C-j>", "<cmd>wincmd j<cr>", { desc = "Window down" })
map("t", "<C-k>", "<cmd>wincmd k<cr>", { desc = "Window up" })
map("t", "<C-l>", "<cmd>wincmd l<cr>", { desc = "Window right" })

map("n", "<leader>,s", "<cmd>source %<cr>", { desc = "Source current file" })
map("n", "<leader>,t", function()
  vim.secure.trust({ action = "allow", path = vim.fn.expand("%:p") })
  vim.notify("Trusted: " .. vim.fn.expand("%:p"))
end, { desc = "Trust current file" })
map("n", "<leader>,r", function()
  vim.loader.reset()
  for _, mod in ipairs({ "options", "keymaps", "autocmds" }) do
    package.loaded[mod] = nil
    require(mod)
  end
  vim.notify("Config reloaded (options/keymaps/autocmds)")
end, { desc = "Reload config" })

map({ "n", "i", "x", "s", "t" }, "<C-CR>", function()
  require("run").run()
end, { desc = "Run current file" })
vim.api.nvim_create_user_command("RunCmd", function(opts)
  require("run").set_command(opts)
end, { nargs = "*", bang = true, complete = "shellcmd", desc = "Show or override the run command" })

map("n", "<C-q>", "<cmd>q<cr>", { desc = "Quit" })
map("n", "<leader>Q", "<cmd>qa!<cr>", { desc = "Quit all (no save)" })

map("n", "<leader>sr", function()
  require("session").restore()
end, { desc = "Restore session (cwd)" })
map("n", "<leader>ss", function()
  require("session").save()
end, { desc = "Save session (cwd)" })

map("n", "<leader>kt", "<cmd>Keytrail tutor<cr>", { desc = "Keytrail tutor" })
map("n", "<leader>kr", "<cmd>Keytrail report 7<cr>", { desc = "Keytrail report (7d)" })
