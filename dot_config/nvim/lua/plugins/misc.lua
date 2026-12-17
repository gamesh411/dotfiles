-- Colorscheme (loaded first from plugins/init.lua)
require("catppuccin").setup({
  flavour = "mocha",
})
vim.cmd.colorscheme("catppuccin")

-- Which-key
local wk = require("which-key")
wk.setup({})
local wk_groups = {
  { "<leader>f", group = "Find" },
  { "<leader>s", group = "Session" },
  { "<leader>g", group = "Git" },
  { "<leader>gd", group = "Diffview" },
  { "<leader>c", group = "Code" },
  { "<leader>t", group = "Terminal" },
  { "<leader>,", group = "Config" },
  { "<leader>b", group = "Buffer" },
  { "<leader>a", group = "AI (99)" },
  { "<leader>u", group = "Toggle" },
}
if vim.fn.exists(":Keytrail") == 2 then
  wk_groups[#wk_groups + 1] = { "<leader>k", group = "Keytrail" }
end
wk.add(wk_groups)

-- Diffview lazy-loads itself on its user commands; no eager setup needed.
vim.keymap.set("n", "<leader>gdo", "<cmd>DiffviewOpen<cr>", { desc = "Open diffview" })
vim.keymap.set("n", "<leader>gdc", "<cmd>DiffviewClose<cr>", { desc = "Close diffview" })
vim.keymap.set("n", "<leader>gdh", "<cmd>DiffviewFileHistory %<cr>", { desc = "File history" })
vim.keymap.set("n", "<leader>gdH", "<cmd>DiffviewFileHistory<cr>", { desc = "Branch history" })
