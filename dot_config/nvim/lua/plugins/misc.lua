-- Colorscheme (load first)
require("catppuccin").setup({
  flavour = "mocha",
})
vim.cmd.colorscheme("catppuccin")

-- Which-key
local wk = require("which-key")
wk.setup({})
wk.add({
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
})

-- Mini.pairs
require("mini.pairs").setup({})

-- Diffview
require("diffview").setup({})
vim.keymap.set("n", "<leader>gdo", "<cmd>DiffviewOpen<cr>", { desc = "Open diffview" })
vim.keymap.set("n", "<leader>gdc", "<cmd>DiffviewClose<cr>", { desc = "Close diffview" })
vim.keymap.set("n", "<leader>gdh", "<cmd>DiffviewFileHistory %<cr>", { desc = "File history" })
vim.keymap.set("n", "<leader>gdH", "<cmd>DiffviewFileHistory<cr>", { desc = "Branch history" })