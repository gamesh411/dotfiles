-- Drag visual selections horizontally, matching visual J/K for vertical moves:
--   - single-line charwise (v): drag the selected slice left/right by chars
--   - blockwise (<C-v>): drag the rectangular slice left/right across lines
--   - linewise (V) or multi-line charwise: shift indentation left/right
local api = vim.api
local fn = vim.fn

local M = {}

local ESC = api.nvim_replace_termcodes("<Esc>", true, false, true)
local CTRL_V = "\22"

local function shift_slice(line, c1, c2, dir, shift)
  if dir > 0 then
    local prefix = fn.strcharpart(line, 0, c1)
    local sel = fn.strcharpart(line, c1, c2 - c1 + 1)
    local jumped = fn.strcharpart(line, c2 + 1, shift)
    local suffix = fn.strcharpart(line, c2 + 1 + shift)
    return prefix .. jumped .. sel .. suffix
  end
  local prefix = fn.strcharpart(line, 0, c1 - shift)
  local jumped = fn.strcharpart(line, c1 - shift, shift)
  local sel = fn.strcharpart(line, c1, c2 - c1 + 1)
  local suffix = fn.strcharpart(line, c2 + 1)
  return prefix .. sel .. jumped .. suffix
end

local function reselect(mode_key, r1, b1, r2, b2)
  vim.cmd("normal! " .. ESC)
  api.nvim_win_set_cursor(0, { r1, b1 })
  vim.cmd("normal! " .. mode_key)
  api.nvim_win_set_cursor(0, { r2, b2 })
end

local function move_charwise(row, anchor_bcol, cursor_bcol, dir, count)
  local line = api.nvim_buf_get_lines(0, row - 1, row, true)[1]
  local total = fn.strchars(line)
  if total == 0 then
    return
  end
  local a = fn.charidx(line, math.max(anchor_bcol - 1, 0))
  local b = fn.charidx(line, math.max(cursor_bcol - 1, 0))
  local forward = b >= a
  local c1, c2 = math.min(a, b), math.max(a, b)
  if vim.o.selection == "exclusive" and c2 > c1 then
    c2 = c2 - 1
  end
  local avail = dir > 0 and (total - 1 - c2) or c1
  local shift = math.min(count, avail)
  if shift <= 0 then
    return
  end

  local new_line = shift_slice(line, c1, c2, dir, shift)
  api.nvim_buf_set_lines(0, row - 1, row, true, { new_line })

  local nc1 = c1 + dir * shift
  local nc2 = c2 + dir * shift
  local b1 = fn.byteidx(new_line, nc1)
  local b2 = fn.byteidx(new_line, nc2)
  if forward then
    reselect("v", row, b1, row, b2)
  else
    reselect("v", row, b2, row, b1)
  end
end

local function move_blockwise(anchor, cursor, dir, count)
  local r1, r2 = math.min(anchor[2], cursor[2]), math.max(anchor[2], cursor[2])
  local lines = api.nvim_buf_get_lines(0, r1 - 1, r2, true)
  local ranges = {}
  local min_avail = count

  for i, line in ipairs(lines) do
    local total = fn.strchars(line)
    if total == 0 then
      return
    end
    local a = fn.charidx(line, math.min(math.max(anchor[3] - 1, 0), math.max(#line - 1, 0)))
    local b = fn.charidx(line, math.min(math.max(cursor[3] - 1, 0), math.max(#line - 1, 0)))
    local c1, c2 = math.min(a, b), math.max(a, b)
    ranges[i] = { c1 = c1, c2 = c2 }
    local avail = dir > 0 and (total - 1 - c2) or c1
    min_avail = math.min(min_avail, avail)
  end

  if min_avail <= 0 then
    return
  end

  local new_lines = {}
  for i, line in ipairs(lines) do
    new_lines[i] = shift_slice(line, ranges[i].c1, ranges[i].c2, dir, min_avail)
  end
  api.nvim_buf_set_lines(0, r1 - 1, r2, true, new_lines)

  local top_r = anchor[2] <= cursor[2] and 1 or #new_lines
  local bot_r = anchor[2] <= cursor[2] and #new_lines or 1
  local forward = cursor[3] >= anchor[3]
  local a_c = (forward and ranges[top_r].c1 or ranges[top_r].c2) + dir * min_avail
  local c_c = (forward and ranges[bot_r].c2 or ranges[bot_r].c1) + dir * min_avail
  reselect(CTRL_V, anchor[2], fn.byteidx(new_lines[top_r], a_c), cursor[2], fn.byteidx(new_lines[bot_r], c_c))
end

-- dir: -1 for left (H), 1 for right (L)
function M.horizontal(dir)
  local mode = fn.mode(1)
  local count = vim.v.count1
  local anchor = fn.getpos("v")
  local cursor = fn.getpos(".")

  if mode == "v" and anchor[2] == cursor[2] then
    move_charwise(anchor[2], anchor[3], cursor[3], dir, count)
  elseif mode == CTRL_V then
    move_blockwise(anchor, cursor, dir, count)
  else
    -- Linewise or multi-line visual: shift indentation and keep selection.
    local op = dir > 0 and ">" or "<"
    vim.cmd(("normal! %d%sgv"):format(count, op))
  end
end

return M
