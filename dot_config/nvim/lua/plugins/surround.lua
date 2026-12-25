local MiniSurround = require("mini.surround")
MiniSurround.setup({
  custom_surroundings = {
    -- Like the builtin `f` (function call), but with square brackets: a subscript or a
    -- generic type such as Python's list[int].
    g = {
      input = { "%f[%w_%.][%w_%.]+%b[]", "^.-%[().*()%]$" },
      output = function()
        local name = MiniSurround.user_input("Name")
        if name == nil then
          return nil
        end
        return { left = name .. "[", right = "]" }
      end,
    },
  },
})

-- VS Code draws no Neovim floats, so the id hint below would never be seen there.
if vim.g.vscode then
  return
end

-- mini.surround reads the surrounding id with a bare getcharstr(), which which-key cannot see,
-- so list the ids in a float while it waits. "input" finds an existing surrounding (sd, sr, sf, sh),
-- "output" adds one (sa, second half of sr).
local surround_ids = {
  input = {
    { "( [ { <", "brackets, also trims inner spaces" },
    { ") ] } >", "brackets" },
    { "b", "nearest of ) ] }" },
    { "q", "nearest of ' \" `" },
    { "f", "function call" },
    { "g", "subscript or generic, list[int]" },
    { "t", "tag" },
    { "?", "prompt for left and right" },
    { "other", "that char on both sides" },
  },
  output = {
    { "( [ { <", "brackets with inner spaces" },
    { ") ] } > b", "brackets" },
    { "q", 'double quotes "' },
    { "f", "function call, prompts for name" },
    { "g", "list[...] style, prompts for name" },
    { "t", "tag, prompts for name" },
    { "?", "prompt for left and right" },
    { "other", "that char on both sides" },
  },
}

local function open_surround_hint(surr_type)
  local items = surround_ids[surr_type]
  if not items then
    return
  end
  local key_width = 0
  for _, item in ipairs(items) do
    key_width = math.max(key_width, #item[1])
  end
  local lines = {}
  for _, item in ipairs(items) do
    table.insert(lines, (" %-" .. key_width .. "s  %s "):format(item[1], item[2]))
  end
  local width = 0
  for _, line in ipairs(lines) do
    width = math.max(width, vim.fn.strdisplaywidth(line))
  end

  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  local ns = vim.api.nvim_create_namespace("surround_hint")
  for i = 1, #lines do
    vim.api.nvim_buf_set_extmark(buf, ns, i - 1, 1, { end_col = 1 + key_width, hl_group = "Special" })
  end
  local win = vim.api.nvim_open_win(buf, false, {
    relative = "editor",
    anchor = "SE",
    row = vim.o.lines - vim.o.cmdheight - 1,
    col = vim.o.columns,
    width = width,
    height = #lines,
    style = "minimal",
    border = "rounded",
    title = (" Surrounding id (%s) "):format(surr_type),
    title_pos = "center",
    focusable = false,
    noautocmd = true,
  })
  vim.cmd.redraw()
  return function()
    pcall(vim.api.nvim_win_close, win, true)
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
  end
end

local orig_getcharstr = _G._surround_orig_getcharstr or vim.fn.getcharstr
_G._surround_orig_getcharstr = orig_getcharstr

vim.fn.getcharstr = function(...)
  -- The id prompt is `pcall(vim.fn.getcharstr)` inside H.user_surround_id(surr_type),
  -- so look a few frames up for it rather than at a fixed level.
  for level = 2, 4 do
    local info = debug.getinfo(level, "S")
    if info and info.source:find("mini/surround%.lua$") then
      local _, surr_type = debug.getlocal(level, 1)
      local close = open_surround_hint(surr_type)
      if not close then
        break
      end
      local ok, res = pcall(orig_getcharstr, ...)
      close()
      if not ok then
        error(res, 0)
      end
      return res
    end
  end
  return orig_getcharstr(...)
end
