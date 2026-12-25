local lsp_cache = {}

local function refresh_lsp_cache(buf)
  if not vim.api.nvim_buf_is_valid(buf) then
    lsp_cache[buf] = nil
    return
  end
  local clients = vim.lsp.get_clients({ bufnr = buf })
  if #clients == 0 then
    lsp_cache[buf] = ""
    return
  end
  local names = {}
  for _, c in ipairs(clients) do
    names[#names + 1] = c.name
  end
  lsp_cache[buf] = table.concat(names, ", ")
end

local lsp_cache_group = vim.api.nvim_create_augroup("LualineLspCache", { clear = true })
vim.api.nvim_create_autocmd({ "LspAttach", "LspDetach" }, {
  group = lsp_cache_group,
  callback = function(ev)
    -- On LspDetach, the detaching client is still listed until the next tick.
    vim.schedule(function()
      refresh_lsp_cache(ev.buf)
    end)
  end,
})
vim.api.nvim_create_autocmd("BufDelete", {
  group = lsp_cache_group,
  callback = function(ev)
    lsp_cache[ev.buf] = nil
  end,
})

local function lsp_server()
  local buf = vim.api.nvim_get_current_buf()
  if lsp_cache[buf] == nil then
    refresh_lsp_cache(buf)
  end
  return lsp_cache[buf] or ""
end

local function mentor_suggest()
  local ok, suggest = pcall(require, "mentor.suggest")
  if not ok or type(suggest.lualine) ~= "function" then
    return ""
  end
  -- Escape literal '%' (e.g. "kv:64%") so Neovim statusline does not parse "% ".
  return (suggest.lualine():gsub("%%", "%%%%"))
end

require("lualine").setup({
  options = {
    theme = "catppuccin-mocha",
  },
  sections = {
    lualine_a = { "mode" },
    lualine_b = { "branch", "diff", "diagnostics" },
    lualine_c = { lsp_server },
    lualine_x = { mentor_suggest, "filetype" },
    lualine_y = { "progress" },
    lualine_z = { "location" },
  },
})
