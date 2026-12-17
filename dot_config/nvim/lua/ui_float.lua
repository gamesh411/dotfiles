-- Shared floating window, text wrapping, and prompt input helpers used by
-- ai_fix.lua and ai_providers.lua.
local api = vim.api

local M = {}

local function break_word(word, width)
  if width <= 1 or vim.fn.strdisplaywidth(word) <= width then
    return { word }
  end
  local chunks = {}
  local chars = vim.fn.strchars(word)
  local start = 0
  while start < chars do
    local lo, hi = 1, chars - start
    while lo < hi do
      local mid = math.floor((lo + hi + 1) / 2)
      if vim.fn.strdisplaywidth(vim.fn.strcharpart(word, start, mid)) <= width then
        lo = mid
      else
        hi = mid - 1
      end
    end
    chunks[#chunks + 1] = vim.fn.strcharpart(word, start, lo)
    start = start + lo
  end
  return chunks
end

function M.wrap_text(text, width)
  local out = {}
  local max_w = math.max(width, 4)
  for para in ((text or "") .. "\n"):gmatch("(.-)\n") do
    local trimmed = para:gsub("%s+$", "")
    if trimmed == "" then
      out[#out + 1] = ""
    else
      local line = ""
      for word in trimmed:gmatch("%S+") do
        for _, part in ipairs(break_word(word, max_w)) do
          if line == "" then
            line = part
          elseif vim.fn.strdisplaywidth(line) + 1 + vim.fn.strdisplaywidth(part) <= max_w then
            line = line .. " " .. part
          else
            out[#out + 1] = line
            line = part
          end
        end
      end
      if line ~= "" then
        out[#out + 1] = line
      end
    end
  end
  return out
end

-- Display-width-aware truncation using binary search over character boundaries.
function M.truncate(text, max_w)
  if max_w <= 0 then
    return ""
  end
  if vim.fn.strdisplaywidth(text) <= max_w then
    return text
  end
  if max_w <= 3 then
    return string.rep(".", max_w)
  end
  local budget = max_w - 3
  local lo, hi = 0, vim.fn.strchars(text)
  while lo < hi do
    local mid = math.floor((lo + hi + 1) / 2)
    if vim.fn.strdisplaywidth(vim.fn.strcharpart(text, 0, mid)) <= budget then
      lo = mid
    else
      hi = mid - 1
    end
  end
  return vim.fn.strcharpart(text, 0, lo) .. "..."
end

function M.clamp_width(preferred, margin)
  local avail = math.max(vim.o.columns - (margin or 2), 10)
  return math.min(preferred, avail)
end

function M.clamp_height(preferred, margin)
  local avail = math.max(vim.o.lines - (margin or 4), 4)
  return math.min(math.max(preferred, 1), avail)
end

local function centered_pos(width, height)
  local cols, total_lines = vim.o.columns, vim.o.lines
  return math.max(math.floor((total_lines - height) / 2) - 1, 0), math.max(math.floor((cols - width) / 2), 0)
end

-- Creates a centered scratch floating window with helpers for rendering,
-- dynamic resizing, extmark highlighting, and buffer-local keymaps.
function M.open_window(opts)
  opts = opts or {}
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  if opts.filetype then
    vim.bo[buf].filetype = opts.filetype
  end

  local max_width = opts.width or 84
  local min_width = opts.min_width or 40
  local pad_x = opts.pad_x or 12
  local function compute_width()
    local target = math.min(math.max(vim.o.columns - pad_x, min_width), max_width)
    return M.clamp_width(target, 2)
  end

  local width = compute_width()
  local init_height = M.clamp_height(opts.height or 10, 4)
  local row, col = centered_pos(width, init_height)

  local win_cfg = {
    relative = "editor",
    width = width,
    height = init_height,
    row = row,
    col = col,
    style = "minimal",
    border = opts.border or "rounded",
    title = opts.title,
    title_pos = opts.title and (opts.title_pos or "center") or nil,
    footer = opts.footer,
    footer_pos = opts.footer and (opts.footer_pos or "center") or nil,
    zindex = opts.zindex or 260,
  }
  local win = api.nvim_open_win(buf, opts.enter ~= false, win_cfg)
  if opts.cursorline ~= nil then
    vim.wo[win].cursorline = opts.cursorline
  end
  if opts.wrap ~= nil then
    vim.wo[win].wrap = opts.wrap
  end

  local ns = opts.ns or api.nvim_create_namespace("ui_float")
  local closed = false

  local handle = {
    buf = buf,
    win = win,
    width = width,
    ns = ns,
  }

  function handle.is_valid()
    return not closed and api.nvim_win_is_valid(win) and api.nvim_buf_is_valid(buf)
  end

  function handle.recompute_width()
    handle.width = compute_width()
    return handle.width
  end

  function handle.close()
    if closed then
      return
    end
    closed = true
    if api.nvim_win_is_valid(win) then
      pcall(api.nvim_win_close, win, true)
    end
  end

  function handle.bmap(lhs, fn, mode)
    vim.keymap.set(mode or "n", lhs, fn, { buffer = buf, silent = true, nowait = true })
  end

  function handle.render(lines, marks, cursor_row)
    if not handle.is_valid() then
      return
    end
    local w = handle.recompute_width()
    local height = M.clamp_height(#lines, 4)
    local r, c = centered_pos(w, height)
    api.nvim_win_set_config(win, {
      relative = "editor",
      width = w,
      height = height,
      row = r,
      col = c,
    })

    vim.bo[buf].modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false

    api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    for _, mk in ipairs(marks or {}) do
      local line = lines[mk.row + 1] or ""
      local s = math.min(mk.col or 0, #line)
      local e = math.min(mk.end_col or #line, #line)
      if e > s then
        pcall(api.nvim_buf_set_extmark, buf, ns, mk.row, s, {
          end_col = e,
          hl_group = mk.hl,
        })
      end
    end

    if cursor_row and cursor_row >= 1 and cursor_row <= #lines then
      pcall(api.nvim_win_set_cursor, win, { cursor_row, 0 })
    end
  end

  if opts.on_resize then
    api.nvim_create_autocmd("VimResized", {
      buffer = buf,
      callback = function()
        if handle.is_valid() then
          opts.on_resize()
        end
      end,
    })
  end

  return handle
end

-- Small floating text input for optional extra instructions or custom replies.
function M.open_text_input(opts)
  local handle = M.open_window({
    filetype = opts.filetype or "ui_float_input",
    width = 76,
    min_width = 44,
    pad_x = 16,
    height = opts.height or 4,
    title = " " .. (opts.title or "Input") .. " ",
    footer = " " .. (opts.footer or "<CR> submit  ·  <Esc>/q cancel") .. " ",
    zindex = opts.zindex or 270,
    wrap = true,
  })

  local function submit()
    local text = table.concat(api.nvim_buf_get_lines(handle.buf, 0, -1, false), "\n")
    text = text:gsub("^%s+", ""):gsub("%s+$", "")
    vim.cmd("stopinsert")
    handle.close()
    if text ~= "" then
      if opts.on_submit then
        opts.on_submit(text)
      end
    elseif opts.on_cancel then
      opts.on_cancel()
    end
  end

  local function cancel()
    vim.cmd("stopinsert")
    handle.close()
    if opts.on_cancel then
      opts.on_cancel()
    end
  end

  handle.bmap("<CR>", submit, "i")
  handle.bmap("<CR>", submit, "n")
  handle.bmap("q", cancel, "n")
  handle.bmap("<Esc>", cancel, "n")
  handle.bmap("<C-c>", cancel, "i")

  vim.schedule(function()
    if handle.is_valid() then
      vim.cmd("startinsert")
    end
  end)

  return handle
end

return M
