local capabilities = require("blink.cmp").get_lsp_capabilities()

vim.lsp.config("clangd", {
  cmd = { "clangd" },
  filetypes = { "c", "cpp", "objc", "objcpp" },
  root_markers = { "compile_commands.json", ".clangd", ".git" },
  capabilities = capabilities,
})

vim.lsp.config("basedpyright", {
  cmd = { "basedpyright-langserver", "--stdio" },
  filetypes = { "python" },
  root_markers = { "pyproject.toml", "setup.py", ".git" },
  capabilities = capabilities,
})

vim.lsp.config("lua_ls", {
  cmd = { "lua-language-server" },
  filetypes = { "lua" },
  root_markers = { ".luarc.json", "stylua.toml", ".git" },
  capabilities = capabilities,
  settings = {
    Lua = {
      workspace = {
        checkThirdParty = false,
        library = { vim.env.VIMRUNTIME },
      },
      telemetry = { enable = false },
    },
  },
})

vim.lsp.config("ols", {
  cmd = { "ols" },
  filetypes = { "odin" },
  root_markers = { "ols.json", ".git" },
  capabilities = capabilities,
})

vim.lsp.config("rust_analyzer", {
  cmd = { "rust-analyzer" },
  filetypes = { "rust" },
  root_markers = { "rust-project.json", ".git" },
  capabilities = capabilities,
})

vim.lsp.config("zls", {
  cmd = { "zls" },
  filetypes = { "zig" },
  root_markers = { "zls.json", "build.zig", ".git" },
  capabilities = capabilities,
})

-- jacket.nvim defines jailsp (lsp/jailsp.lua) and enables it itself; this merges blink's
-- capabilities over that. Homebrew owns the toolchain, so the plugin must never download its own.
vim.g.jai = { toolchain = { auto_download = "never" } }
vim.lsp.config("jailsp", { capabilities = capabilities })

vim.lsp.enable({ "clangd", "basedpyright", "lua_ls", "ols", "rust_analyzer", "zls" })

-- LSP keymaps on attach; the rest come from Neovim's defaults (grn, gra, grr, gri, grt, gO, K, <C-w>d); signature help is blink.cmp's <C-k>
vim.api.nvim_create_autocmd("LspAttach", {
  group = vim.api.nvim_create_augroup("LspKeymaps", {}),
  callback = function(ev)
    local buf = ev.buf
    vim.keymap.set("n", "gd", vim.lsp.buf.definition, { buffer = buf, desc = "Go to definition" })
    vim.keymap.set("n", "gD", vim.lsp.buf.declaration, { buffer = buf, desc = "Go to declaration" })
    vim.keymap.set("n", "<leader>ci", vim.lsp.buf.incoming_calls, { buffer = buf, desc = "Incoming calls" })
    vim.keymap.set("n", "<leader>co", vim.lsp.buf.outgoing_calls, { buffer = buf, desc = "Outgoing calls" })
  end,
})
