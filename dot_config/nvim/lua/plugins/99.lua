-- Lazy-loaded setup and keymaps for ThePrimeagen/99, global AI provider
-- routing, and diagnostic/note auto-fixer.
local M = {}

local initialized = false

local function log_path()
  local cwd = vim.uv.cwd() or "nvim"
  local tail = vim.fn.fnamemodify(cwd, ":h:t") .. "-" .. vim.fs.basename(cwd)
  tail = tail:gsub("[^%w%._%-]", "_"):gsub("^_+", "")
  if tail == "" then
    tail = "root"
  end
  return "/tmp/" .. tail .. ".99.log"
end

function M.ensure()
  local _99 = require("99")
  if initialized then
    return _99
  end

  -- blink.compat bridges 99's completion source into blink.cmp's 99prompt filetype.
  pcall(function()
    require("blink.compat").setup({})
  end)

  local AutoProvider = require("ai_providers").setup(_99)
  local md_files = vim.uv.os_uname().sysname == "Darwin" and { "AGENTS.md", "CLAUDE.md" }
    or { "AGENTS.md", "CLAUDE.md", "agents.md" }

  _99.setup({
    provider = AutoProvider,
    logger = {
      type = "file",
      level = _99.WARN,
      path = log_path(),
      print_on_error = true,
    },
    -- Sandboxed agent CLIs require the temp output file inside the workspace CWD.
    tmp_dir = "./tmp",
    completion = {
      files = {},
      source = "blink",
    },
    md_files = md_files,
  })

  require("ai_prompts").install(_99)
  initialized = true
  return _99
end

local function open_prompt(action)
  return function()
    local _99 = M.ensure()
    _99[action]({})
    vim.schedule(function()
      vim.cmd("startinsert")
    end)
  end
end

local map = vim.keymap.set

map("x", "<leader>av", open_prompt("visual"), { desc = "99: visual edit selection" })
map("n", "<leader>ad", open_prompt("vibe"), { desc = "99: vibe" })
map("n", "<leader>as", open_prompt("search"), { desc = "99: search" })
map("n", "<leader>at", open_prompt("tutorial"), { desc = "99: tutorial" })

map("n", "<leader>af", function()
  require("ai_fix").fix()
end, { desc = "99: fix diagnostic / note" })
map("x", "<leader>af", function()
  require("ai_fix").fix({ visual = true })
end, { desc = "99: fix diagnostics in selection" })

map("n", "<leader>ap", function()
  require("ai_providers").select_provider()
end, { desc = "AI: select provider / effort (99 + Mentor)" })
map("n", "<leader>am", function()
  require("ai_providers").select_model()
end, { desc = "AI: select model (99 + Mentor)" })

map("n", "<leader>ax", function()
  if initialized then
    require("99").stop_all_requests()
  end
end, { desc = "99: stop all requests" })
map("n", "<leader>ao", function()
  M.ensure().open()
end, { desc = "99: open" })
map("n", "<leader>aC", function()
  M.ensure().clear_previous_requests()
end, { desc = "99: clear previous requests" })

return M
