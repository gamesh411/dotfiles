-- Drag visual selections vertically (J/K) and horizontally (H/L):
--   - vertical (J/K): move selected lines up/down, clamped to buffer bounds,
--     preserving visual mode (v / V / <C-v>) and selection direction
--   - single-line charwise (v): drag the selected grapheme slice left/right
--   - blockwise (<C-v>): drag the rectangular slice left/right across lines
--   - linewise (V) or multi-line charwise: shift indentation left/right
local api = vim.api
local fn = vim.fn

local M = {}

local ESC = api.nvim_replace_termcodes("<Esc>", true, false, true)
local CTRL_V = "\22"

-- Split line into Vim grapheme clusters (base character + combining marks)
-- and record each cluster's 0-based start and inclusive end byte offsets.
local function split_clusters(line)
  local clusters = fn.split(line, "\\zs")
  local starts, ends = {}, {}
  local b = 0
  for i, ch in ipairs(clusters) do
    starts[i] = b
    b = b + #ch
    ends[i] = b - 1
  end
  return clusters, starts, ends
end

-- Map a 0-based byte offset to its 1-based cluster index.
local function byte_to_cluster(starts, ends, bcol)
  local n = #starts
  if n == 0 then
    return nil
  end
  if bcol <= 0 then
    return 1
  end
  for i = 1, n do
    if bcol >= starts[i] and bcol <= ends[i] then
      return i
    end
  end
  return n
end

-- Shift clusters[c1..c2] (1-based inclusive) by `shift` clusters in `dir` (-1 or 1).
local function shift_clusters(clusters, c1, c2, dir, shift)
  local out = {}
  if dir > 0 then
    for i = 1, c1 - 1 do
      out[#out + 1] = clusters[i]
    end
    for i = c2 + 1, c2 + shift do
      out[#out + 1] = clusters[i]
    end
    for i = c1, c2 do
      out[#out + 1] = clusters[i]
    end
    for i = c2 + shift + 1, #clusters do
      out[#out + 1] = clusters[i]
    end
  else
    for i = 1, c1 - shift - 1 do
      out[#out + 1] = clusters[i]
    end
    for i = c1, c2 do
      out[#out + 1] = clusters[i]
    end
    for i = c1 - shift, c1 - 1 do
      out[#out + 1] = clusters[i]
    end
    for i = c2 + 1, #clusters do
      out[#out + 1] = clusters[i]
    end
  end
  return table.concat(out)
end

-- Compute 0-based byte column for a visual endpoint, accounting for `selection=exclusive`.
local function endpoint_bcol(line, starts, cluster_idx, is_right_end)
  if vim.o.selection == "exclusive" and is_right_end then
    if cluster_idx < #starts then
      return starts[cluster_idx + 1], false
    end
    return starts[#starts] or 0, true -- needs one `l` past EOL in visual mode
  end
  return starts[cluster_idx] or 0, false
end

local function reselect(mode_key, r1, b1, r2, b2, step_past_end_anchor, step_past_end_cursor)
  vim.cmd("normal! " .. ESC)
  api.nvim_win_set_cursor(0, { r1, b1 })
  vim.cmd("normal! " .. mode_key)
  if step_past_end_anchor then
    vim.cmd("normal! l")
  end
  api.nvim_win_set_cursor(0, { r2, b2 })
  if step_past_end_cursor then
    vim.cmd("normal! l")
  end
end

local function move_charwise(anchor, cursor, dir, count)
  local row = anchor[2]
  local line = api.nvim_buf_get_lines(0, row - 1, row, true)[1]
  local clusters, starts, ends = split_clusters(line)
  local total = #clusters
  if total == 0 then
    return
  end

  local exclusive = vim.o.selection == "exclusive"
  local reg = fn.getregionpos(anchor, cursor, { type = "v", exclusive = exclusive })
  if #reg == 0 then
    return
  end
  local c1 = byte_to_cluster(starts, ends, reg[1][1][3] - 1)
  local c2 = byte_to_cluster(starts, ends, reg[1][2][3] - 1)
  if not c1 or not c2 then
    return
  end

  local forward = cursor[3] >= anchor[3]
  local avail = dir > 0 and (total - c2) or (c1 - 1)
  local shift = math.min(count, avail)
  if shift <= 0 then
    return
  end

  local new_line = shift_clusters(clusters, c1, c2, dir, shift)
  api.nvim_buf_set_lines(0, row - 1, row, true, { new_line })

  local _, nstarts = split_clusters(new_line)
  local nc1, nc2 = c1 + dir * shift, c2 + dir * shift
  local b_left = nstarts[nc1] or 0
  local b_right, past_eol = endpoint_bcol(new_line, nstarts, nc2, true)
  if forward then
    reselect("v", row, b_left, row, b_right, false, past_eol)
  else
    reselect("v", row, b_right, row, b_left, past_eol, false)
  end
end

local function move_blockwise(anchor, cursor, dir, count)
  local exclusive = vim.o.selection == "exclusive"
  local reg = fn.getregionpos(anchor, cursor, { type = CTRL_V, exclusive = exclusive })
  if #reg == 0 then
    return
  end

  local r1, r2 = reg[1][1][2], reg[#reg][2][2]
  local lines = api.nvim_buf_get_lines(0, r1 - 1, r2, true)
  local per_line = {}
  local min_avail = count

  for i, entry in ipairs(reg) do
    local line = lines[i]
    local clusters, starts, ends = split_clusters(line)
    local total = #clusters
    if total == 0 then
      return
    end
    local c1 = byte_to_cluster(starts, ends, entry[1][3] - 1)
    local c2 = byte_to_cluster(starts, ends, entry[2][3] - 1)
    if not c1 or not c2 then
      return
    end
    per_line[i] = { clusters = clusters, c1 = c1, c2 = c2 }
    local avail = dir > 0 and (total - c2) or (c1 - 1)
    min_avail = math.min(min_avail, avail)
  end

  if min_avail <= 0 then
    return
  end

  local new_lines = {}
  for i, item in ipairs(per_line) do
    new_lines[i] = shift_clusters(item.clusters, item.c1, item.c2, dir, min_avail)
  end
  api.nvim_buf_set_lines(0, r1 - 1, r2, true, new_lines)

  local top_idx = anchor[2] <= cursor[2] and 1 or #new_lines
  local bot_idx = anchor[2] <= cursor[2] and #new_lines or 1
  local forward = cursor[3] >= anchor[3]
  local _, top_starts = split_clusters(new_lines[top_idx])
  local _, bot_starts = split_clusters(new_lines[bot_idx])

  local a_c = (forward and per_line[top_idx].c1 or per_line[top_idx].c2) + dir * min_avail
  local c_c = (forward and per_line[bot_idx].c2 or per_line[bot_idx].c1) + dir * min_avail
  local a_b, a_past = endpoint_bcol(new_lines[top_idx], top_starts, a_c, not forward)
  local c_b, c_past = endpoint_bcol(new_lines[bot_idx], bot_starts, c_c, forward)
  reselect(CTRL_V, anchor[2], a_b, cursor[2], c_b, a_past, c_past)
end

-- dir: -1 for up (K), 1 for down (J)
function M.vertical(dir)
  local mode = fn.mode(1)
  local count = vim.v.count1
  local anchor = fn.getpos("v")
  local cursor = fn.getpos(".")
  local r1, r2 = math.min(anchor[2], cursor[2]), math.max(anchor[2], cursor[2])
  local total = api.nvim_buf_line_count(0)
  local avail = dir > 0 and (total - r2) or (r1 - 1)
  local shift = math.min(count, avail)
  if shift <= 0 then
    return
  end

  local old_anchor_ind = fn.indent(anchor[2])
  local old_cursor_ind = fn.indent(cursor[2])

  vim.cmd("normal! " .. ESC)
  local target = dir > 0 and (r2 + shift) or (r1 - 1 - shift)
  vim.cmd(("silent %d,%dmove %d"):format(r1, r2, target))

  local nr1, nr2 = r1 + dir * shift, r2 + dir * shift
  api.nvim_win_set_cursor(0, { nr1, 0 })
  vim.cmd(("silent normal! %d=="):format(nr2 - nr1 + 1))

  local na_row = anchor[2] + dir * shift
  local nc_row = cursor[2] + dir * shift
  if mode == "V" then
    reselect("V", na_row, 0, nc_row, 0, false, false)
    return
  end

  local function adjusted_col(new_row, orig_bcol, old_ind)
    local line = api.nvim_buf_get_lines(0, new_row - 1, new_row, true)[1] or ""
    if #line == 0 then
      return 0
    end
    local delta = fn.indent(new_row) - old_ind
    return math.min(math.max((orig_bcol - 1) + delta, 0), #line - 1)
  end

  local a_col = adjusted_col(na_row, anchor[3], old_anchor_ind)
  local c_col = adjusted_col(nc_row, cursor[3], old_cursor_ind)
  reselect(mode, na_row, a_col, nc_row, c_col, false, false)
end

-- dir: -1 for left (H), 1 for right (L)
function M.horizontal(dir)
  local mode = fn.mode(1)
  local count = vim.v.count1
  local anchor = fn.getpos("v")
  local cursor = fn.getpos(".")

  if mode == "v" and anchor[2] == cursor[2] then
    move_charwise(anchor, cursor, dir, count)
  elseif mode == CTRL_V then
    move_blockwise(anchor, cursor, dir, count)
  else
    -- Linewise or multi-line visual: shift indentation and keep selection.
    local op = dir > 0 and ">" or "<"
    vim.cmd(("normal! %d%sgv"):format(count, op))
  end
end

return M
