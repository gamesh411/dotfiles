local in_vscode = vim.fn.exists("g:vscode") == 1

if not in_vscode then
  -- Registered before vim.pack.add, which fires the install event.
  vim.api.nvim_create_autocmd("PackChanged", {
    callback = function(ev)
      local d = ev.data
      if d.kind ~= "install" and d.kind ~= "update" then
        return
      end
      if d.spec.name == "telescope-fzf-native.nvim" then
        vim.system({ "make" }, { cwd = d.path }):wait()
      end
      -- blink.cmp is not built here: its library is keyed by the checked-out commit,
      -- and plugins/blink.lua builds it on the next start when that commit has none.
    end,
  })

  vim.pack.add({
    "https://github.com/ThePrimeagen/99.git",
    "https://github.com/saghen/blink.cmp.git",
    "https://github.com/saghen/blink.compat.git",
    "https://github.com/saghen/blink.lib.git",
    "https://github.com/catppuccin/nvim.git",
    "https://github.com/stevearc/conform.nvim.git",
    "https://github.com/sindrets/diffview.nvim.git",
    "https://github.com/lewis6991/gitsigns.nvim.git",
    "https://github.com/matteopolak/jacket.nvim.git",
    "https://github.com/nvim-lualine/lualine.nvim.git",
    "https://github.com/nvim-tree/nvim-web-devicons.git",
    "https://github.com/stevearc/oil.nvim.git",
    "https://github.com/nvim-lua/plenary.nvim.git",
    "https://github.com/nvim-telescope/telescope-fzf-native.nvim.git",
    "https://github.com/nvim-telescope/telescope.nvim.git",
  })
end

vim.pack.add({
  "https://github.com/tpope/vim-repeat.git",
  "https://github.com/folke/which-key.nvim.git",
  "https://github.com/echasnovski/mini.surround.git",
  "https://github.com/nvim-treesitter/nvim-treesitter.git",
  "https://github.com/nvim-treesitter/nvim-treesitter-textobjects.git",
  "https://codeberg.org/andyg/leap.nvim.git",
})

require("plugins.treesitter")
require("plugins.leap")
require("plugins.surround")

if in_vscode then
  return
end

require("plugins.telescope")
require("plugins.lsp")
require("plugins.conform")
require("plugins.blink")
require("plugins.gitsigns")
require("plugins.misc")
require("plugins.lualine")
require("plugins.oil")
require("plugins.99")
