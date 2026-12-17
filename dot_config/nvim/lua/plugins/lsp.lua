local capabilities = require("blink.cmp").get_lsp_capabilities()
local uv_script = require("uv_script")

vim.lsp.config("clangd", {
  cmd = { "clangd" },
  filetypes = { "c", "cpp", "objc", "objcpp" },
  root_markers = { { "compile_commands.json", ".clangd" }, ".git" },
  capabilities = capabilities,
})

-- A client has one interpreter, so reuse only matches the same root and interpreter:
-- a uv script never shares a server with its project or with another script's environment.
local function same_python_env(client, config)
  return client.name == config.name
    and not client:is_stopped()
    and client.root_dir == config.root_dir
    and vim.tbl_get(client.settings, "python", "pythonPath")
      == vim.tbl_get(config.settings or {}, "python", "pythonPath")
end

local PYTHON_ROOT_MARKERS = {
  "pyproject.toml",
  "basedpyrightconfig.json",
  "pyrightconfig.json",
  "setup.py",
  "setup.cfg",
  "requirements.txt",
  "Pipfile",
  ".git",
}

local function python_root(bufnr, path)
  local root = vim.fs.root(bufnr, PYTHON_ROOT_MARKERS)
  if root then
    return root
  end
  if path == "" then
    return nil
  end
  local dir = vim.fs.normalize(vim.fs.dirname(path))
  local home = vim.env.HOME and vim.fs.normalize(vim.env.HOME) or nil
  if dir == "/" or dir == home then
    return nil
  end
  return dir
end

vim.lsp.config("basedpyright", {
  cmd = { "basedpyright-langserver", "--stdio" },
  filetypes = { "python" },
  capabilities = capabilities,
  reuse_client = same_python_env,
  -- uv scripts keep their dependencies outside any venv basedpyright would discover,
  -- so they get their own client pointed at the script environment's interpreter.
  root_dir = function(bufnr, on_dir)
    local path = vim.api.nvim_buf_get_name(bufnr)
    if path == "" then
      return
    end
    local root = python_root(bufnr, path)
    if not uv_script.is_script(path) then
      return on_dir(root)
    end
    uv_script.python(
      path,
      vim.schedule_wrap(function(python, err)
        if
          not vim.api.nvim_buf_is_valid(bufnr)
          or not vim.api.nvim_buf_is_loaded(bufnr)
          or vim.api.nvim_buf_get_name(bufnr) ~= path
          or vim.bo[bufnr].filetype ~= "python"
        then
          return
        end
        if not python then
          vim.notify("uv script environment unavailable: " .. vim.trim(err or "unknown error"), vim.log.levels.WARN)
          return on_dir(root)
        end
        local config = vim.deepcopy(vim.lsp.config.basedpyright)
        config.root_dir = vim.fs.dirname(path)
        config.settings = vim.tbl_deep_extend("force", config.settings or {}, {
          python = { pythonPath = python },
        })
        vim.lsp.start(config, { bufnr = bufnr, reuse_client = same_python_env })
      end)
    )
  end,
})

vim.lsp.config("lua_ls", {
  cmd = { "lua-language-server" },
  filetypes = { "lua" },
  root_markers = { { ".luarc.json", ".luarc.jsonc", "stylua.toml" }, ".git" },
  capabilities = capabilities,
  settings = {
    Lua = {
      runtime = { version = "LuaJIT" },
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
  root_markers = { { "Cargo.toml", "rust-project.json" }, ".git" },
  capabilities = capabilities,
})

vim.lsp.config("zls", {
  cmd = { "zls" },
  filetypes = { "zig" },
  root_markers = { { "zls.json", "build.zig" }, ".git" },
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
