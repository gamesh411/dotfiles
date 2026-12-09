local conform = require("conform")

conform.setup({
  formatters_by_ft = {
    c = { "clang-format" },
    cpp = { "clang-format" },
    python = { "darker" },
    lua = { "stylua" },
    odin = { "odinfmt" },
    jai = { "jaifmt" },
  },
  formatters = {
    -- conform has no jaifmt built-in, and jailsp has no textDocument/formatting to fall back on.
    jaifmt = {
      command = "jaifmt",
      args = { "--stdin" },
      range_args = function(_, ctx)
        local function offset(pos)
          return vim.api.nvim_buf_get_offset(ctx.buf, pos[1] - 1) + pos[2]
        end
        return { "--stdin", "--range", ("%d:%d"):format(offset(ctx.range.start), offset(ctx.range["end"])) }
      end,
      -- jaifmt reads [format] from the jacket.toml nearest its working directory.
      cwd = function(_, ctx)
        return ctx.dirname
      end,
      -- Text on stdin carries no path, so the [format] ignore list has to be asked about separately.
      condition = function(_, ctx)
        return vim.system({ "jaifmt", "--is-ignored", ctx.filename }):wait().code ~= 0
      end,
    },
  },
  default_format_opts = { lsp_format = "fallback" },
})

local M = {}

-- conform.formatexpr() reports success even with no formatter, which would make
-- gq a no-op in prose buffers like gitcommit; hand those back to textwidth wrapping.
function M.formatexpr()
  local formatters, lsp = conform.list_formatters_to_run()
  if #formatters == 0 and not lsp then
    return 1
  end
  return conform.formatexpr()
end

-- gq goes through conform; gw stays plain textwidth reflow
vim.o.formatexpr = "v:lua.require'plugins.conform'.formatexpr()"

-- Format only the lines gitsigns reports as changed against the index
local function format_dirty()
  local hunks = require("gitsigns").get_hunks()
  if not hunks then
    vim.notify("Buffer is not tracked by git", vim.log.levels.WARN)
    return
  end
  local ranges = {}
  for _, hunk in ipairs(hunks) do
    if hunk.added.count > 0 then
      local first = hunk.added.start
      local last = first + hunk.added.count - 1
      table.insert(ranges, { start = { first, 0 }, ["end"] = { last, #vim.fn.getline(last) } })
    end
  end
  if #ranges == 0 then
    vim.notify("No dirty lines to format", vim.log.levels.INFO)
    return
  end
  -- Bottom-up, so a range that changes its line count cannot shift the ones still to format.
  table.sort(ranges, function(x, y)
    return x.start[1] > y.start[1]
  end)
  for _, range in ipairs(ranges) do
    conform.format({ range = range, lsp_format = "fallback" })
  end
end

vim.keymap.set("n", "<leader>cf", format_dirty, { desc = "Format dirty lines" })
vim.keymap.set("n", "<leader>cF", function()
  conform.format({ lsp_format = "fallback" })
end, { desc = "Format file" })
vim.keymap.set("v", "<leader>cf", function()
  conform.format({ lsp_format = "fallback" })
end, { desc = "Format selection" })

return M
