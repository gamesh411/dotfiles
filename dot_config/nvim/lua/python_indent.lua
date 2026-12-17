-- PEP 8 / Black-style Python indenter: one shiftwidth per hanging bracket or block, closing
-- brackets aligned with their opener, string/comment-safe lexing without regex synstack(),
-- and blank-line awareness inside indented blocks.
local M = {}

local MAX_LOOKBACK = 200
local OPENERS = { ["("] = true, ["["] = true, ["{"] = true }
local MATCHING_OPEN = { [")"] = "(", ["]"] = "[", ["}"] = "{" }

local function is_stop_stmt(code)
  return code:match("^%s*return%f[^%w_]") ~= nil
    or code:match("^%s*break%f[^%w_]") ~= nil
    or code:match("^%s*continue%f[^%w_]") ~= nil
    or code:match("^%s*raise%f[^%w_]") ~= nil
    or code:match("^%s*pass%f[^%w_]") ~= nil
end

local function is_one_liner_header(code)
  return code:match("^%s*if%f[^%w_]") ~= nil
    or code:match("^%s*elif%f[^%w_]") ~= nil
    or code:match("^%s*for%f[^%w_]") ~= nil
    or code:match("^%s*while%f[^%w_]") ~= nil
    or code:match("^%s*try%f[^%w_]") ~= nil
    or code:match("^%s*with%f[^%w_]") ~= nil
    or code:match("^%s*match%f[^%w_]") ~= nil
    or code:match("^%s*async%s+for%f[^%w_]") ~= nil
    or code:match("^%s*async%s+with%f[^%w_]") ~= nil
end

local function is_dedent_opener(kind, code)
  if kind == "elif" then
    return code:match("^%s*if%f[^%w_]") ~= nil or code:match("^%s*elif%f[^%w_]") ~= nil
  elseif kind == "else" then
    return code:match("^%s*if%f[^%w_]") ~= nil
      or code:match("^%s*elif%f[^%w_]") ~= nil
      or code:match("^%s*for%f[^%w_]") ~= nil
      or code:match("^%s*while%f[^%w_]") ~= nil
      or code:match("^%s*try%f[^%w_]") ~= nil
      or code:match("^%s*except%f[^%w_]") ~= nil
      or code:match("^%s*async%s+for%f[^%w_]") ~= nil
  elseif kind == "except" then
    return code:match("^%s*try%f[^%w_]") ~= nil or code:match("^%s*except%f[^%w_]") ~= nil
  elseif kind == "finally" then
    return code:match("^%s*try%f[^%w_]") ~= nil
      or code:match("^%s*except%f[^%w_]") ~= nil
      or code:match("^%s*else%f[^%w_]") ~= nil
  elseif kind == "case" then
    return code:match("^%s*case%f[^%w_]") ~= nil
  end
  return false
end

local function is_case_clause(line)
  -- `case` is a PEP 634 soft keyword: reject ordinary variable/assignment/attribute
  -- uses like `case = 2`, `case += 1`, `case.foo`, `case: int = 1`.
  local rest = line:match("^%s*case%s+(.+)$")
  if not rest then
    return false
  end
  if rest:match("^[=:,%)%]]") or rest:match("^[+%-%*/%%&|^@]=?") or rest:match("^<<=") or rest:match("^>>=") then
    return false
  end
  if rest:match("^//=") or rest:match("^%*%*=") then
    return false
  end
  return true
end

local function dedent_kind(line)
  if line:match("^%s*elif%f[^%w_]") then
    return "elif"
  elseif line:match("^%s*else%f[^%w_]") then
    return "else"
  elseif line:match("^%s*except%f[^%w_]") then
    return "except"
  elseif line:match("^%s*finally%f[^%w_]") then
    return "finally"
  elseif is_case_clause(line) then
    return "case"
  end
  return nil
end

-- If `start_lnum` starts inside a multiline Treesitter string node, pull the scan window back
-- to that string's first line so triple-quote tracking starts from a clean state.
local function adjust_window_start(start_lnum)
  if start_lnum <= 1 then
    return 1
  end
  local ok, node = pcall(vim.treesitter.get_node, { pos = { start_lnum - 1, 0 } })
  if not ok or not node then
    return start_lnum
  end
  while node do
    if node:type() == "string" then
      local sr = node:start()
      if sr + 1 < start_lnum then
        return sr + 1
      end
      break
    end
    node = node:parent()
  end
  return start_lnum
end

-- Scans lines `[start_lnum, end_lnum]` tracking triple-quoted strings, single-line strings,
-- `#` comments, and open brackets. Returns:
--   in_string: boolean (whether `end_lnum` ends inside an unclosed triple-quoted string)
--   stack: list of `{ lnum = integer, char = string }` unclosed openers
--   info: map of lnum -> `{ code = string, closed_from = integer|nil, ends_in_string = boolean }`
local function scan_lines(start_lnum, end_lnum)
  local lines = vim.api.nvim_buf_get_lines(0, start_lnum - 1, end_lnum, false)
  local stack = {}
  local triple = nil
  local triple_start = nil
  local info = {}

  for idx, raw in ipairs(lines) do
    local r = start_lnum + idx - 1
    local i, n = 1, #raw
    local code_end = n
    local closed_from = nil
    local started_in_triple = triple ~= nil

    while i <= n do
      if triple then
        local c = raw:sub(i, i)
        if c == "\\" then
          i = i + 2
        elseif raw:sub(i, i + 2) == triple then
          if triple_start and (not closed_from or triple_start < closed_from) then
            closed_from = triple_start
          end
          triple = nil
          triple_start = nil
          i = i + 3
        else
          i = i + 1
        end
      else
        local c = raw:sub(i, i)
        if c == "#" then
          code_end = i - 1
          break
        elseif c == '"' or c == "'" then
          if raw:sub(i, i + 2) == c .. c .. c then
            triple = c .. c .. c
            triple_start = r
            i = i + 3
          else
            local q = c
            i = i + 1
            while i <= n do
              local sc = raw:sub(i, i)
              if sc == "\\" then
                i = i + 2
              elseif sc == q then
                i = i + 1
                break
              else
                i = i + 1
              end
            end
          end
        elseif OPENERS[c] then
          stack[#stack + 1] = { lnum = r, char = c }
          i = i + 1
        elseif MATCHING_OPEN[c] then
          local want = MATCHING_OPEN[c]
          local match_idx = nil
          for k = #stack, 1, -1 do
            if stack[k].char == want then
              match_idx = k
              break
            end
          end
          if match_idx then
            local opener = stack[match_idx]
            for k = #stack, match_idx, -1 do
              stack[k] = nil
            end
            if not closed_from or opener.lnum < closed_from then
              closed_from = opener.lnum
            end
          end
          i = i + 1
        else
          i = i + 1
        end
      end
    end

    info[r] = {
      code = started_in_triple and "" or raw:sub(1, code_end),
      closed_from = closed_from,
      ends_in_string = triple ~= nil,
    }
  end

  return triple ~= nil, stack, info
end

local function find_matching_block(lnum, max_indent, kind, info, sw)
  local r = lnum - 1
  local case_candidate = nil
  while r >= 1 do
    if info[r] and info[r].closed_from and info[r].closed_from < r then
      r = info[r].closed_from
    end
    local raw = vim.fn.getline(r)
    if not raw:match("^%s*$") then
      local code = info[r] and info[r].code or raw:gsub("#.*$", "")
      if not code:match("^%s*$") then
        local ind = vim.fn.indent(r)
        if kind == "case" then
          if ind < max_indent then
            if is_case_clause(code) and code:match(":%s*$") then
              if not case_candidate then
                case_candidate = ind
              end
              max_indent = ind
            elseif code:match("^%s*match%f[^%w_]") and code:match(":%s*$") then
              return case_candidate or (ind + sw)
            else
              -- Reached a non-match enclosing block; this `case` is not inside a `match`.
              return nil
            end
          end
        elseif ind < max_indent then
          if is_dedent_opener(kind, code) then
            return ind
          end
          -- Do not skip past an unrelated enclosing block header at a shallower indent.
          max_indent = ind
        end
      end
    end
    r = r - 1
  end
  return nil
end

function M.indent()
  local lnum = vim.v.lnum
  if lnum <= 1 then
    return 0
  end

  local sw = vim.fn.shiftwidth()
  local line = vim.fn.getline(lnum)
  local start_lnum = adjust_window_start(math.max(1, lnum - MAX_LOOKBACK))
  local in_string, stack, info = scan_lines(start_lnum, lnum - 1)

  -- Preserve user indentation inside multiline strings / docstrings.
  if in_string then
    return -1
  end

  -- Explicit backslash line continuation on the immediately preceding line.
  local prev_raw = info[lnum - 1] and info[lnum - 1].code or ""
  if prev_raw:match("\\%s*$") then
    local prev2_raw = (lnum > 2 and info[lnum - 2]) and info[lnum - 2].code or ""
    if prev2_raw:match("\\%s*$") then
      return vim.fn.indent(lnum - 1)
    end
    return vim.fn.indent(lnum - 1) + sw
  end

  -- Closing bracket at the start of the current line aligns with its opener's line.
  if line:match("^%s*[%])}]") then
    if #stack > 0 then
      return vim.fn.indent(stack[#stack].lnum)
    end
    return 0
  end

  -- Inside an unclosed bracket: one shiftwidth past the line that opened it.
  if #stack > 0 then
    return vim.fn.indent(stack[#stack].lnum) + sw
  end

  local plnum = vim.fn.prevnonblank(lnum - 1)
  if plnum == 0 then
    return 0
  end

  local pinfo = info[plnum]
  local plcode = pinfo and pinfo.code or vim.fn.getline(plnum):gsub("#.*$", "")

  -- If the previous non-blank line closed a multiline bracketed construct or ended a
  -- backslash continuation, the statement's base indent comes from where it started.
  local plnumstart = (pinfo and pinfo.closed_from) or plnum
  while plnumstart > start_lnum do
    local above = info[plnumstart - 1]
    if above and above.code:match("\\%s*$") then
      plnumstart = plnumstart - 1
    else
      break
    end
  end
  local plindent = vim.fn.indent(plnumstart)

  -- Previous code line ends a block header (`:` outside comments/strings).
  if plcode:match(":%s*$") then
    return plindent + sw
  end

  -- Current line starts with a dedenting clause keyword (`elif`, `else`, `except`, `finally`, `case`).
  local kind = dedent_kind(line)
  if kind then
    if kind ~= "case" and is_one_liner_header(plcode) then
      return plindent
    end
    local matched = find_matching_block(lnum, plindent, kind, info, sw)
    if matched or kind ~= "case" then
      local target = matched or math.max(plindent - sw, 0)
      if vim.fn.indent(lnum) <= target then
        return -1
      end
      return target
    end
  end

  -- Previous statement exits the current block (`return`, `break`, `continue`, `raise`, `pass`).
  local is_blank = line:match("^%s*$") ~= nil
  local start_code = (info[plnumstart] and info[plnumstart].code) or plcode
  if is_stop_stmt(start_code) then
    local target = math.max(plindent - sw, 0)
    if not is_blank and vim.fn.indent(lnum) <= target then
      return -1
    end
    return target
  end

  -- Existing non-empty line: never pull an already-dedented line back into the previous block.
  if not is_blank then
    if vim.fn.indent(lnum) < plindent then
      return -1
    end
    return plindent
  end

  -- New empty line (o / O / <CR>): keep the enclosing block's indent after a line or a single
  -- blank line; after 2+ blank lines with no indented code below, drop to column 0.
  if lnum - plnum <= 2 then
    return plindent
  end
  local next = vim.fn.nextnonblank(lnum + 1)
  if next > 0 and vim.fn.indent(next) > 0 then
    return math.min(plindent, vim.fn.indent(next))
  end
  return 0
end

return M
