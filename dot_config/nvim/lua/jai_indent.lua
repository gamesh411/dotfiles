-- Indents Jai by bracket nesting, the way jaifmt lays code out: one level per line that leaves
-- a `{`, `(` or `[` open, and inside an if-switch one more for the statements under each `case`.
-- Each line is worked out from the previous code line; only a line that closes a bracket opened
-- further up searches for it, so reindenting a file stays linear.
local M = {}

local PAIR = { ["}"] = { "{", "}" }, [")"] = { "(", ")" }, ["]"] = { "\\[", "\\]" } }

-- Brackets in strings, here-strings, character literals and comments do not nest.
local SKIP = [[synIDattr(synID(line('.'), col('.'), 0), 'name') =~# 'String\|Comment\|Char']]

local function syntax_at(lnum, col)
  return vim.fn.synIDattr(vim.fn.synID(lnum, col, 0), "name")
end

-- Lines inside a here-string or a block comment are text, not code. A here-string's last line
-- (its `Label`-highlighted terminator) also stays where it is, but may go on with code.
local function is_text(lnum, with_terminator)
  local col = vim.fn.indent(lnum) + 1
  local name = syntax_at(lnum, col)
  if name == "jaiHereString" or (with_terminator and name == "Label") then
    return true
  end
  return name == "jaiBlockComment" and vim.fn.getline(lnum):sub(col, col + 1) ~= "/*"
end

-- The indent of the line holding the bracket that the closer at (lnum, col) closes, or nil.
local function opener_indent(lnum, col, closer)
  local view = vim.fn.winsaveview()
  vim.api.nvim_win_set_cursor(0, { lnum, col - 1 })
  local pair = PAIR[closer]
  local found = vim.fn.searchpair(pair[1], "", pair[2], "bnW", SKIP)
  vim.fn.winrestview(view)
  return found > 0 and vim.fn.indent(found) or nil
end

-- The brackets of `line` outside strings, character literals and comments: { char, col }.
local function brackets(line)
  local found = {}
  local i, n = 1, #line
  while i <= n do
    local c = line:sub(i, i)
    if c == '"' then
      i = i + 1
      while i <= n and line:sub(i, i) ~= '"' do
        i = i + (line:sub(i, i) == "\\" and 2 or 1)
      end
    elseif line:sub(i, i + 1) == "//" then
      break
    elseif line:sub(i, i + 1) == "/*" then
      local close = line:find("*/", i + 2, true)
      if not close then
        break
      end
      i = close + 1
    elseif c:find("[%[{(%]})]") then
      found[#found + 1] = { c, i }
    end
    i = i + 1
  end
  return found
end

local function is_comment_only(lnum)
  local trimmed = vim.fn.getline(lnum):match("^%s*(.-)%s*$")
  if trimmed == "" then
    return true
  end
  if vim.startswith(trimmed, "//") then
    return true
  end
  if vim.startswith(trimmed, "/*") and vim.endswith(trimmed, "*/") and not trimmed:sub(3, -3):find("*/", 1, true) then
    return true
  end
  return false
end

local function is_case(line)
  return line:match("^%s*case%f[^%w_]") ~= nil
end

function M.indent()
  local lnum = vim.v.lnum
  local line = vim.fn.getline(lnum)
  if line ~= "" and is_text(lnum, true) then
    return -1
  end

  local closer_col, closer = line:match("^%s*()([%]})])")
  if closer then
    return opener_indent(lnum, closer_col, closer) or 0
  end

  local prev = vim.fn.prevnonblank(lnum - 1)
  while prev > 0 and (is_text(prev) or is_comment_only(prev)) do
    prev = vim.fn.prevnonblank(prev - 1)
  end
  if prev == 0 then
    return 0
  end
  local prev_line = vim.fn.getline(prev)
  local sw = vim.fn.shiftwidth()
  local indent = vim.fn.indent(prev)

  -- Closers that start the previous line were already dedented with it; any other closer that
  -- matches nothing on that line ends a bracket from further up, whose line sets the indent.
  local open, leading, last_unmatched = 0, true, nil
  for _, b in ipairs(brackets(prev_line)) do
    local char, col = b[1], b[2]
    if leading and not prev_line:sub(1, col - 1):match("^[%s%]})]*$") then
      leading = false
    end
    if PAIR[char] then
      if open > 0 then
        open = open - 1
      elseif not leading then
        last_unmatched = b
      end
    else
      open = open + 1
    end
  end
  if open > 0 then
    indent = indent + sw
  elseif last_unmatched then
    indent = opener_indent(prev, last_unmatched[2], last_unmatched[1]) or indent
  end

  if open == 0 then
    if is_case(line) and not is_case(prev_line) then
      -- The previous line is a statement under the last case.
      indent = indent - sw
    elseif not is_case(line) and is_case(prev_line) then
      indent = indent + sw
    end
  end
  return math.max(indent, 0)
end

return M
