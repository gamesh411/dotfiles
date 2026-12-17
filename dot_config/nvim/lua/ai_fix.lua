-- Fix diagnostics and inline mentor notes on the current line (or visual
-- selection) using 99's vibe agent.
--   - 1 item: dispatches immediately with zero extra prompts.
--   - Multiple items: opens a compact floating picker with live full-message
--     preview, 1-9 instant selection, 'a' to fix all, and 'e' to add context.
--   - Straightforward fix: agent edits directly, buffer reloads via checktime,
--     quiet summary notification (no focus stolen).
--   - Ambiguous / non-trivial tradeoff: agent returns STATUS: CLARIFY with
--     concrete options; a follow-up popup lets you pick an option or type a
--     custom reply (deferred cleanly until InsertLeave if you are typing).
local api = vim.api
local ui = require("ui_float")

local M = {}

local ns = api.nvim_create_namespace("ai_fix_ui")

local SEVERITY_META = {
  [vim.diagnostic.severity.ERROR] = { tag = "E", hl = "DiagnosticError", rank = 1 },
  [vim.diagnostic.severity.WARN] = { tag = "W", hl = "DiagnosticWarn", rank = 2 },
  [vim.diagnostic.severity.INFO] = { tag = "I", hl = "DiagnosticInfo", rank = 3 },
  [vim.diagnostic.severity.HINT] = { tag = "H", hl = "DiagnosticHint", rank = 4 },
}

local pending_clarifies = {}
local clarify_open = false
local defer_group = api.nvim_create_augroup("AiFixDefer", { clear = true })

local function collapse_ws(s)
  return (s:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", ""))
end

local wrap_text = ui.wrap_text
local truncate = ui.truncate

local function severity_name(sev)
  if sev == vim.diagnostic.severity.ERROR then
    return "ERROR"
  elseif sev == vim.diagnostic.severity.WARN then
    return "WARN"
  elseif sev == vim.diagnostic.severity.INFO then
    return "INFO"
  elseif sev == vim.diagnostic.severity.HINT then
    return "HINT"
  end
  return "NOTE"
end

-- Collect every Neovim diagnostic (LSP, linters, mentor passive markers) plus
-- any saved nvim-mentor notes anchored on 0-based rows [r1, r2].
function M.collect(bufnr, r1, r2)
  local items = {}
  local seen = {}

  for row = r1, r2 do
    for _, d in ipairs(vim.diagnostic.get(bufnr, { lnum = row })) do
      local src = d.source or "diagnostic"
      local msg = (d.message or ""):gsub("^%s+", ""):gsub("%s+$", "")
      if msg ~= "" then
        local col = (d.col or 0) + 1
        local key = ("%d:%d:%s:%s:%s"):format(row, col, src, tostring(d.code or ""), msg)
        if not seen[key] then
          seen[key] = true
          local meta = SEVERITY_META[d.severity] or { tag = "N", hl = "DiagnosticInfo", rank = 5 }
          local is_mentor = src == "mentor"
          items[#items + 1] = {
            lnum = row + 1,
            col = col,
            source = src,
            severity = d.severity,
            severity_name = severity_name(d.severity),
            code = d.code,
            message = msg,
            tag = is_mentor and "M" or meta.tag,
            hl = is_mentor and "DiagnosticHint" or meta.hl,
            rank = is_mentor and 3.5 or meta.rank,
          }
        end
      end
    end
  end

  -- Include saved nvim-mentor notes on the same line(s) if loaded.
  local ok_notes, notes = pcall(require, "mentor.notes")
  if ok_notes and type(notes.list) == "function" then
    for _, entry in ipairs(notes.list()) do
      local h = entry.hint
      if h and h.bufnr == bufnr and h.anchor and type(h.items) == "table" then
        local indexes = vim.tbl_keys(h.items)
        table.sort(indexes)
        for _, idx in ipairs(indexes) do
          local line = h:item_line(idx) or h:range()
          if line and line >= r1 + 1 and line <= r2 + 1 then
            local msg = h:item_text(idx)
            local key = ("%d:mentor:%s"):format(line - 1, msg)
            if msg and msg ~= "" and not seen[key] then
              seen[key] = true
              items[#items + 1] = {
                lnum = line,
                col = 1,
                source = "mentor-note",
                severity = vim.diagnostic.severity.INFO,
                severity_name = "NOTE",
                message = msg,
                tag = "M",
                hl = "DiagnosticInfo",
                rank = 3.6,
              }
            end
          end
        end
      end
    end
  end

  table.sort(items, function(a, b)
    if a.lnum ~= b.lnum then
      return a.lnum < b.lnum
    end
    if a.rank ~= b.rank then
      return a.rank < b.rank
    end
    if a.col ~= b.col then
      return a.col < b.col
    end
    return a.message < b.message
  end)

  return items
end

-- Parse the agent's <TEMP_FILE> output into:
--   { status = "clarify", question = string, options = { { label, detail }, ... } }
--   { status = "fixed", summary = string|nil, qfix_items = table }
--   { status = "failed", summary = string }
function M.parse_response(raw)
  local text = (raw or ""):gsub("\r\n", "\n")
  -- Strip optional surrounding markdown code fence if the model added one.
  local fenced = text:match("^%s*```%w*\n(.-)\n```%s*$")
  if fenced then
    text = fenced
  end

  if text:match("^%s*$") then
    return { status = "failed", summary = "agent returned an empty response" }
  end

  local status_line = text:match("STATUS:%s*(%u+)")
  local QFixHelpers = require("99.ops.qfix-helpers")

  if status_line == "CLARIFY" then
    local q_lines = {}
    local options = {}
    local in_question = false

    for line in (text .. "\n"):gmatch("(.-)\n") do
      local q = line:match("^%s*QUESTION:%s*(.*)$")
      local opt = line:match("^%s*OPTION:%s*(.+)$")
      if q then
        in_question = true
        if q ~= "" then
          q_lines[#q_lines + 1] = q
        end
      elseif opt then
        in_question = false
        local label, detail = opt:match("^(.-)%s*|%s*(.+)$")
        if label and detail then
          options[#options + 1] = { label = collapse_ws(label), detail = collapse_ws(detail) }
        else
          local clean = collapse_ws(opt)
          options[#options + 1] = { label = clean, detail = clean }
        end
      elseif in_question and not line:match("^%s*STATUS:") then
        local trimmed = line:gsub("^%s+", ""):gsub("%s+$", "")
        if trimmed ~= "" then
          q_lines[#q_lines + 1] = trimmed
        end
      end
    end

    local question = table.concat(q_lines, "\n")
    if question == "" then
      question = "The agent needs your input before applying a fix."
    end
    return {
      status = "clarify",
      question = question,
      options = options,
    }
  end

  local summary = text:match("SUMMARY:%s*([^\n]+)")
  if summary then
    summary = collapse_ws(summary)
  end

  if status_line and status_line ~= "FIXED" then
    return {
      status = "failed",
      summary = summary or ("agent returned STATUS: " .. status_line),
    }
  end

  local qfix_items = QFixHelpers.create_qfix_entries(text)
  if not status_line and not summary and #qfix_items == 0 then
    return {
      status = "failed",
      summary = "unrecognized agent response: " .. truncate(collapse_ws(text), 80),
    }
  end

  return {
    status = "fixed",
    summary = summary,
    qfix_items = qfix_items,
  }
end

local function format_items_for_prompt(items)
  local parts = {}
  for i, item in ipairs(items) do
    local code_part = item.code and (" [" .. tostring(item.code) .. "]") or ""
    local loc = (item.end_lnum and item.end_lnum > item.lnum)
        and ("Lines %d-%d, col %d"):format(item.lnum, item.end_lnum, item.col)
      or ("Line %d, col %d"):format(item.lnum, item.col)
    parts[#parts + 1] = ("%d. %s (%s, %s%s): %s"):format(
      i,
      loc,
      item.source,
      item.severity_name,
      code_part,
      item.message
    )
  end
  return table.concat(parts, "\n")
end

local function line_snippet(bufnr, items)
  local min_l, max_l = items[1].lnum, items[1].end_lnum or items[1].lnum
  for _, item in ipairs(items) do
    min_l = math.min(min_l, item.lnum)
    max_l = math.max(max_l, item.end_lnum or item.lnum)
  end
  local total = api.nvim_buf_line_count(bufnr)
  local from = math.max(min_l - 8, 1)
  local to = math.min(max_l + 8, total)
  local lines = api.nvim_buf_get_lines(bufnr, from - 1, to, false)
  local numbered = {}
  for idx, l in ipairs(lines) do
    local lnum = from + idx - 1
    local mark = (lnum >= min_l and lnum <= max_l) and ">" or " "
    numbered[#numbered + 1] = ("%s %4d | %s"):format(mark, lnum, l)
  end
  return table.concat(numbered, "\n")
end

function M.build_prompt(spec)
  local parts = {
    ("Target file: %s"):format(spec.full_path),
    "",
    "Diagnostics / inline notes to resolve:",
    format_items_for_prompt(spec.items),
  }

  if spec.snippet and spec.snippet ~= "" then
    parts[#parts + 1] = ""
    parts[#parts + 1] = "Relevant code snippet around the target line(s):"
    parts[#parts + 1] = spec.snippet
  end

  if spec.extra_note and spec.extra_note ~= "" then
    parts[#parts + 1] = ""
    parts[#parts + 1] = "Additional user guidance: " .. spec.extra_note
  end

  if spec.resolution then
    parts[#parts + 1] = ""
    parts[#parts + 1] = "Previous clarification question asked:"
    parts[#parts + 1] = spec.resolution.question
    parts[#parts + 1] = ""
    parts[#parts + 1] = "User's chosen resolution: " .. spec.resolution.choice
    parts[#parts + 1] = ""
    parts[#parts + 1] = table.concat({
      "The user has decided how to proceed. Implement the fix directly in the codebase now.",
      "Keep edits minimal, idiomatic, and scoped to the diagnostic.",
      "Then write ONLY the following format into <TEMP_FILE>:",
      "STATUS: FIXED",
      "SUMMARY: <one concise sentence describing the change>",
      "<one or more standard 99 location lines: /abs/path:lnum:col,span,short note>",
    }, "\n")
  else
    parts[#parts + 1] = ""
    parts[#parts + 1] = table.concat({
      "Instructions:",
      "1. Read enough surrounding context in the codebase to understand the issue thoroughly.",
      "2. Decide whether the fix is straightforward and unambiguous:",
      "   - STRAIGHTFORWARD (clear bug fix, missing import, type fix, localized improvement with no meaningful design tradeoff):",
      "     Apply the edit directly to the file(s). Keep changes minimal and idiomatic.",
      "     Write to <TEMP_FILE>:",
      "     STATUS: FIXED",
      "     SUMMARY: <one concise sentence describing what you changed>",
      "     <standard 99 location lines: /abs/path:lnum:col,span,short note>",
      "   - NOT STRAIGHTFORWARD (multiple valid design directions, public API/behavior change, or missing intent):",
      "     Do NOT modify any source files yet.",
      "     Write to <TEMP_FILE>:",
      "     STATUS: CLARIFY",
      "     QUESTION: <concise 1-3 sentence explanation of the ambiguity or tradeoff>",
      "     OPTION: <Short label (recommended)> | <Concrete change you will make if chosen>",
      "     OPTION: <Short label> | <Concrete change you will make if chosen>",
      "     (Provide 2 to 4 concrete options, best recommendation first.)",
      "Always write the result to <TEMP_FILE> and end the session immediately after.",
    }, "\n")
  end

  return table.concat(parts, "\n")
end

local function open_text_input(title, subtitle, on_submit, on_cancel)
  return ui.open_text_input({
    title = title,
    footer = subtitle,
    filetype = "ai_fix_input",
    zindex = 270,
    on_submit = on_submit,
    on_cancel = on_cancel,
  })
end

local run_vibe
local present_next_clarify

-- Interactive Follow-Up Resolution popup when the agent returns STATUS: CLARIFY.
local function open_clarify_popup(payload)
  clarify_open = true
  api.nvim_clear_autocmds({ group = defer_group })

  local spec = payload.spec
  local parsed = payload.parsed
  local options = parsed.options or {}

  local show_diag = false
  local row_to_choice = {}
  local render

  local handle = ui.open_window({
    filetype = "ai_fix_clarify",
    width = 84,
    min_width = 40,
    height = 12,
    title = " 99 Fix · Choose Resolution ",
    zindex = 260,
    ns = ns,
    cursorline = true,
    wrap = false,
    on_resize = function()
      render(false)
    end,
  })

  local function finish_close()
    handle.close()
    clarify_open = false
    if #pending_clarifies > 0 then
      vim.schedule(present_next_clarify)
    end
  end

  local function first_choice_row()
    local first_row
    for row_idx in pairs(row_to_choice) do
      if not first_row or row_idx < first_row then
        first_row = row_idx
      end
    end
    return first_row
  end

  render = function(move_to_first)
    local w = handle.recompute_width()
    local inner_w = math.max(w - 4, 8)
    local lines = {}
    local marks = {}
    row_to_choice = {}

    local function add(text, hl)
      lines[#lines + 1] = text
      if hl then
        marks[#marks + 1] = { row = #lines - 1, col = 0, end_col = #text, hl = hl }
      end
    end

    local short_file = vim.fn.fnamemodify(spec.full_path, ":~:.")
    local header = (" %s:%d  (%d item%s)"):format(
      short_file,
      spec.items[1].lnum,
      #spec.items,
      #spec.items == 1 and "" or "s"
    )
    add(header, "Comment")

    if show_diag then
      add(string.rep("-", w - 2), "Comment")
      for _, item in ipairs(spec.items) do
        local prefix = (" [%s] "):format(item.source)
        for idx, wl in ipairs(wrap_text(prefix .. item.message, inner_w)) do
          add(" " .. wl, idx == 1 and item.hl or "Comment")
        end
      end
    end

    add(string.rep("-", w - 2), "Comment")
    add(" Agent question", "Title")
    for _, wl in ipairs(wrap_text(parsed.question, inner_w)) do
      add("  " .. wl)
    end

    add("")
    add(" Choose how to resolve", "Title")

    for i, opt in ipairs(options) do
      local label_line = ("  [%d] %s"):format(i, opt.label)
      add(label_line)
      local row_idx = #lines
      row_to_choice[row_idx] = { kind = "option", index = i, opt = opt }
      marks[#marks + 1] = {
        row = row_idx - 1,
        col = 2,
        end_col = 4 + #tostring(i),
        hl = "Special",
      }
      if opt.detail and opt.detail ~= "" and opt.detail ~= opt.label then
        for _, wl in ipairs(wrap_text(opt.detail, math.max(inner_w - 6, 8))) do
          add("      " .. wl, "Comment")
          row_to_choice[#lines] = { kind = "option", index = i, opt = opt }
        end
      end
    end

    add("  [e] Write a custom reply...")
    local custom_row = #lines
    row_to_choice[custom_row] = { kind = "custom" }
    marks[#marks + 1] = { row = custom_row - 1, col = 2, end_col = 5, hl = "Function" }

    add("")
    add(string.rep("-", w - 2), "Comment")
    add(" 1-9 / <CR> apply   e custom   d toggle diagnostic   q/<Esc> dismiss", "Comment")

    handle.render(lines, marks, move_to_first and first_choice_row() or nil)
  end

  local function dispatch_choice(choice_text)
    finish_close()
    if api.nvim_buf_is_valid(spec.bufnr) then
      local cur_path = api.nvim_buf_get_name(spec.bufnr)
      if cur_path ~= "" and cur_path ~= spec.full_path then
        vim.notify("99 fix aborted: buffer path changed since clarification was requested", vim.log.levels.WARN)
        return
      end
    elseif vim.fn.filereadable(spec.full_path) == 0 then
      vim.notify("99 fix aborted: target file no longer exists", vim.log.levels.WARN)
      return
    end
    local next_spec = vim.tbl_extend("force", spec, {
      resolution = {
        question = parsed.question,
        choice = choice_text,
      },
    })
    run_vibe(next_spec)
  end

  local function ask_custom()
    handle.close()
    open_text_input("99 Fix · Custom Resolution", "<CR> send  ·  <Esc>/q back", function(reply)
      clarify_open = false
      dispatch_choice(reply)
    end, function()
      open_clarify_popup(payload)
    end)
  end

  handle.bmap("q", finish_close)
  handle.bmap("<Esc>", finish_close)
  handle.bmap("e", ask_custom)
  handle.bmap("d", function()
    show_diag = not show_diag
    render(true)
  end)
  handle.bmap("<CR>", function()
    local row = api.nvim_win_get_cursor(handle.win)[1]
    local entry = row_to_choice[row]
    if not entry then
      return
    end
    if entry.kind == "custom" then
      ask_custom()
    else
      local text = entry.opt.label
      if entry.opt.detail and entry.opt.detail ~= entry.opt.label then
        text = text .. " - " .. entry.opt.detail
      end
      dispatch_choice(text)
    end
  end)

  for i = 1, math.min(#options, 9) do
    handle.bmap(tostring(i), function()
      local opt = options[i]
      local text = opt.label
      if opt.detail and opt.detail ~= opt.label then
        text = text .. " - " .. opt.detail
      end
      dispatch_choice(text)
    end)
  end

  render(true)
end

local function can_present_now()
  if clarify_open then
    return false
  end
  if vim.fn.getcmdwintype() ~= "" then
    return false
  end
  local mode = vim.fn.mode(1):sub(1, 1)
  local cur_win = api.nvim_get_current_win()
  local in_float = api.nvim_win_get_config(cur_win).relative ~= ""
  return mode == "n" and not in_float
end

present_next_clarify = function()
  if #pending_clarifies == 0 then
    api.nvim_clear_autocmds({ group = defer_group })
    return
  end
  if can_present_now() then
    local next_payload = table.remove(pending_clarifies, 1)
    open_clarify_popup(next_payload)
    return
  end

  api.nvim_clear_autocmds({ group = defer_group })
  api.nvim_create_autocmd({ "ModeChanged", "WinEnter", "CmdlineLeave", "CmdwinLeave" }, {
    group = defer_group,
    callback = function()
      vim.schedule(function()
        if #pending_clarifies > 0 and can_present_now() then
          present_next_clarify()
        end
      end)
    end,
  })
end

local function enqueue_clarify(payload)
  pending_clarifies[#pending_clarifies + 1] = payload
  if can_present_now() then
    present_next_clarify()
  else
    vim.notify(
      "99 fix needs your choice (opens when you return to Normal mode, or press <leader>af)",
      vim.log.levels.INFO
    )
    present_next_clarify()
  end
end

run_vibe = function(spec)
  local _99 = require("plugins.99").ensure()
  local Prompt = require("99.prompt")
  local CleanUp = require("99.ops.clean-up")

  local state = _99.__get_state()
  if not state then
    vim.notify("99 fix: 99 is not set up", vim.log.levels.ERROR)
    return nil
  end

  -- Flush unsaved buffer changes so the agent edits the current file state.
  -- Abort if saving fails so the agent never operates on stale disk contents.
  if api.nvim_buf_is_valid(spec.bufnr) and vim.bo[spec.bufnr].modified then
    local ok, err = api.nvim_buf_call(spec.bufnr, function()
      return pcall(vim.cmd, "silent update")
    end)
    if not ok or vim.bo[spec.bufnr].modified then
      vim.notify(
        "99 fix aborted: could not save buffer (" .. tostring(err or "buffer still modified") .. ")",
        vim.log.levels.ERROR
      )
      return nil
    end
  end

  local prompt_text = M.build_prompt(spec)
  local context = Prompt.vibe(state)
  context.full_path = spec.full_path

  local short_title = spec.resolution and ("fix clarify: " .. spec.resolution.choice)
    or ("fix: " .. collapse_ws(spec.items[1].message))
  context.user_prompt = truncate(short_title, 72)
  context:add_prompt_content(prompt_text)

  local label = #spec.items == 1
      and ("[%s] %s"):format(spec.items[1].source, truncate(collapse_ws(spec.items[1].message), 54))
    or ("%d diagnostics on line %d"):format(#spec.items, spec.items[1].lnum)
  vim.notify("99 fix: working on " .. label, vim.log.levels.INFO)

  context:start_request(CleanUp.make_observer(context, function(status, response)
    if status == "cancelled" then
      vim.notify("99 fix: cancelled", vim.log.levels.INFO)
      return
    end
    if status == "failed" then
      vim.notify("99 fix failed: " .. truncate(collapse_ws(response or "unknown error"), 100), vim.log.levels.ERROR)
      return
    end

    local parsed = M.parse_response(response)
    if parsed.status == "failed" then
      vim.notify(
        "99 fix failed: " .. truncate(collapse_ws(parsed.summary or "unknown error"), 100),
        vim.log.levels.ERROR
      )
      return
    end
    if parsed.status == "clarify" then
      context.data = {
        type = "vibe",
        response = response,
        qfix_items = {},
      }
      vim.schedule(function()
        enqueue_clarify({ spec = spec, parsed = parsed })
      end)
      return
    end

    context.data = {
      type = "vibe",
      response = response,
      qfix_items = parsed.qfix_items,
    }
    vim.schedule(function()
      -- Snapshot changedticks of loaded file buffers before checktime so we
      -- notify nvim-mentor selectively on buffers that actually changed.
      local before_ticks = {}
      for _, b in ipairs(api.nvim_list_bufs()) do
        if api.nvim_buf_is_loaded(b) and vim.bo[b].buftype == "" and api.nvim_buf_get_name(b) ~= "" then
          before_ticks[b] = api.nvim_buf_get_changedtick(b)
        end
      end
      if vim.fn.getcmdwintype() == "" then
        pcall(vim.cmd, "silent! checktime")
      end
      local changed_bufs = {}
      for b, old_tick in pairs(before_ticks) do
        if api.nvim_buf_is_valid(b) and api.nvim_buf_get_changedtick(b) ~= old_tick then
          changed_bufs[b] = true
        end
      end
      for _, qf in ipairs(parsed.qfix_items or {}) do
        if qf.filename then
          local b = vim.fn.bufnr(qf.filename)
          if b ~= -1 and api.nvim_buf_is_loaded(b) then
            changed_bufs[b] = true
          end
        end
      end
      for b in pairs(changed_bufs) do
        -- Trigger mentor's note sweep and selective per-function passive refresh
        -- without running unrelated BufWritePost hooks.
        pcall(api.nvim_exec_autocmds, "BufWritePost", {
          group = "mentor_notes",
          buffer = b,
          modeline = false,
        })
        pcall(api.nvim_exec_autocmds, "BufWritePost", {
          group = "mentor_passive",
          buffer = b,
          modeline = false,
        })
      end
      local msg = parsed.summary
      if not msg or msg == "" then
        msg = #parsed.qfix_items > 0
            and ("applied (%d location%s)"):format(#parsed.qfix_items, #parsed.qfix_items == 1 and "" or "s")
          or "completed"
      end
      if #parsed.qfix_items > 1 then
        msg = msg .. (" (%d locations, <leader>ao to inspect)"):format(#parsed.qfix_items)
      end
      vim.notify("99 fix: " .. msg, vim.log.levels.INFO)
    end)
  end))

  return context.xid
end

-- Compact floating picker when multiple diagnostics/notes sit on the line(s).
local function open_picker(bufnr, full_path, items)
  local selected = 1
  local list_start = 1
  local render

  local handle = ui.open_window({
    filetype = "ai_fix_picker",
    width = 86,
    min_width = 40,
    height = 10,
    title = (" 99 Fix · Pick Diagnostic (%d) "):format(#items),
    zindex = 260,
    ns = ns,
    cursorline = true,
    wrap = false,
    on_resize = function()
      render()
    end,
  })

  local function current_index()
    if not handle.is_valid() then
      return nil
    end
    local row = api.nvim_win_get_cursor(handle.win)[1]
    local idx = row - list_start + 1
    if idx >= 1 and idx <= #items then
      return idx
    end
    return nil
  end

  render = function()
    local w = handle.recompute_width()
    local inner_w = math.max(w - 4, 8)
    local lines = {}
    local marks = {}

    local function add(text, hl)
      lines[#lines + 1] = text
      if hl then
        marks[#marks + 1] = { row = #lines - 1, col = 0, end_col = #text, hl = hl }
      end
    end

    for i, item in ipairs(items) do
      local prefix = (" %d  %s [%s] "):format(i, item.tag, item.source)
      local msg_w = math.max(inner_w - vim.fn.strdisplaywidth(prefix), 8)
      local line = prefix .. truncate(collapse_ws(item.message), msg_w)
      add(line)
      local r = #lines - 1
      marks[#marks + 1] = { row = r, col = 1, end_col = 1 + #tostring(i), hl = "Special" }
      local tag_col = 3 + #tostring(i)
      marks[#marks + 1] = { row = r, col = tag_col, end_col = tag_col + 1, hl = item.hl }
      local src_col = tag_col + 2
      marks[#marks + 1] = { row = r, col = src_col, end_col = src_col + #item.source + 2, hl = "Comment" }
    end

    -- Live full-message preview for the currently highlighted diagnostic.
    local cur = items[selected]
    add(string.rep("-", w - 2), "Comment")
    add((" Line %d · %s · %s"):format(cur.lnum, cur.source, cur.severity_name), cur.hl)
    for _, wl in ipairs(wrap_text(cur.message, inner_w)) do
      add(" " .. wl)
    end
    add(string.rep("-", w - 2), "Comment")
    add(" 1-9/<CR> fix   a fix all   e add note & fix   q/<Esc> cancel", "Comment")

    handle.render(lines, marks, list_start + selected - 1)
  end

  local function launch(chosen, extra_note)
    handle.close()
    run_vibe({
      bufnr = bufnr,
      full_path = full_path,
      items = chosen,
      snippet = line_snippet(bufnr, chosen),
      extra_note = extra_note,
    })
  end

  local function step(delta)
    local idx = current_index() or selected
    selected = ((idx - 1 + delta) % #items) + 1
    render()
  end

  api.nvim_create_autocmd("CursorMoved", {
    buffer = handle.buf,
    callback = function()
      local idx = current_index()
      if idx and idx ~= selected then
        selected = idx
        render()
      end
    end,
  })

  handle.bmap("j", function()
    step(1)
  end)
  handle.bmap("<Down>", function()
    step(1)
  end)
  handle.bmap("k", function()
    step(-1)
  end)
  handle.bmap("<Up>", function()
    step(-1)
  end)
  handle.bmap("q", handle.close)
  handle.bmap("<Esc>", handle.close)
  handle.bmap("<CR>", function()
    local idx = current_index()
    if idx then
      launch({ items[idx] })
    end
  end)
  handle.bmap("a", function()
    launch(items)
  end)
  handle.bmap("e", function()
    local idx = current_index() or selected
    local chosen = { items[idx] }
    handle.close()
    open_text_input("99 Fix · Extra Guidance", "<CR> fix  ·  <Esc>/q back", function(note)
      run_vibe({
        bufnr = bufnr,
        full_path = full_path,
        items = chosen,
        snippet = line_snippet(bufnr, chosen),
        extra_note = note,
      })
    end, function()
      open_picker(bufnr, full_path, items)
    end)
  end)

  for i = 1, math.min(#items, 9) do
    handle.bmap(tostring(i), function()
      launch({ items[i] })
    end)
  end

  render()
end

-- Entry point for normal mode (current line) and visual mode (selected lines).
function M.fix(opts)
  opts = opts or {}

  -- If a deferred clarification is waiting, surface it immediately.
  if #pending_clarifies > 0 then
    local next_payload = table.remove(pending_clarifies, 1)
    open_clarify_popup(next_payload)
    return
  end

  local bufnr = api.nvim_get_current_buf()
  local full_path = api.nvim_buf_get_name(bufnr)
  if full_path == "" or vim.bo[bufnr].buftype ~= "" then
    vim.notify("99 fix: save this buffer to a file first", vim.log.levels.WARN)
    return
  end

  local r1, r2
  if opts.visual then
    local vpos = vim.fn.getpos("v")[2] - 1
    local cpos = vim.fn.getpos(".")[2] - 1
    r1, r2 = math.min(vpos, cpos), math.max(vpos, cpos)
    vim.cmd("normal! " .. api.nvim_replace_termcodes("<Esc>", true, false, true))
  else
    local row = api.nvim_win_get_cursor(0)[1] - 1
    r1, r2 = row, row
  end

  local items = M.collect(bufnr, r1, r2)
  if #items == 0 then
    local col = api.nvim_win_get_cursor(0)[2] + 1
    local loc_label = r1 == r2 and ("Line %d"):format(r1 + 1) or ("Lines %d-%d"):format(r1 + 1, r2 + 1)
    open_text_input(("99 Fix · %s (describe fix)"):format(loc_label), "<CR> fix  ·  <Esc>/q cancel", function(note)
      local synthetic = {
        {
          lnum = r1 + 1,
          end_lnum = r2 + 1,
          col = col,
          source = "user",
          severity = vim.diagnostic.severity.INFO,
          severity_name = "REQUEST",
          message = note,
        },
      }
      run_vibe({
        bufnr = bufnr,
        full_path = full_path,
        items = synthetic,
        snippet = line_snippet(bufnr, synthetic),
      })
    end)
    return
  end

  if #items == 1 then
    run_vibe({
      bufnr = bufnr,
      full_path = full_path,
      items = items,
      snippet = line_snippet(bufnr, items),
    })
    return
  end

  open_picker(bufnr, full_path, items)
end

-- Exposed for tests / programmatic inspection.
function M._pending_clarify()
  return pending_clarifies[1]
end

return M
