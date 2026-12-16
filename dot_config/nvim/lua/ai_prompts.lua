-- Improved system prompts for ThePrimeagen/99, applied cleanly on top of
-- _99.__get_state().prompts without modifying vim.pack's checkout.
--
-- Fixes key flaws in 99's built-in prompt-settings.lua:
--   1. Contradiction: upstream's shared output_file() tells tutorial and
--      search to "Return only the code."
--   2. Visual edits: lacked strict indentation preservation and no-markdown-fence
--      rules, and Prompt:finalize() duplicated the selection as <FunctionText>.
--   3. Vibe: copy-pasted search's "search results" examples, omitted current
--      file/cursor context, and lacked exit/no-read-tmp rules.
--   4. Search & Tutorial: lacked explicit read-only guardrails, verification
--      standards, and clean formatting rules.
local M = {}

local function surrounding_context(range, radius)
  local start_row = range.start:to_vim()
  local end_row = range.end_:to_vim()
  local total = vim.api.nvim_buf_line_count(range.buffer)
  local from = math.max(start_row - radius, 0)
  local to = math.min(end_row + 1 + radius, total)
  local lines = vim.api.nvim_buf_get_lines(range.buffer, from, to, false)
  local numbered = {}
  for i, line in ipairs(lines) do
    local lnum = from + i
    local mark = (lnum >= start_row + 1 and lnum <= end_row + 1) and ">" or " "
    numbered[i] = ("%s %4d | %s"):format(mark, lnum, line)
  end
  return table.concat(numbered, "\n")
end

local function current_cursor_context()
  local buf = vim.api.nvim_get_current_buf()
  local path = vim.api.nvim_buf_get_name(buf)
  if path == "" or vim.bo[buf].buftype ~= "" then
    return ""
  end
  local pos = vim.api.nvim_win_get_cursor(0)
  local ft = vim.bo[buf].filetype
  return string.format(
    "<CurrentEditorContext>\nFile: %s\nLine: %d, Col: %d\nFiletype: %s\n</CurrentEditorContext>\n",
    path,
    pos[1],
    pos[2] + 1,
    ft ~= "" and ft or "unknown"
  )
end

local prompts = {
  role = function()
    return "You are a senior software engineer focused on clear, idiomatic, robust, and minimal changes."
  end,

  visual_selection = function(range)
    local ft = vim.bo[range.buffer].filetype
    return string.format(
      [[
You are replacing an exact visual selection in Neovim with updated code.

Rules:
- Replace ONLY the code inside <SELECTION_CONTENT>. Never include surrounding lines from <SURROUNDING_CONTEXT>.
- Preserve the exact leading indentation, style, naming, and idioms of <SURROUNDING_CONTEXT>.
- If <SELECTION_CONTENT> contains inline notes or TODO directives asking for changes, implement them and remove pure prompt notes once fulfilled.
- Handle edge cases and errors cleanly without adding unnecessary abstraction or commentary.
- Write ONLY raw replacement code to <TEMP_FILE>. No markdown code fences (```), no prose, no explanations.
- Do not modify any repository file directly; write only to <TEMP_FILE>.

<Language>%s</Language>
<SELECTION_LOCATION>
%s
</SELECTION_LOCATION>
<SELECTION_CONTENT>
%s
</SELECTION_CONTENT>
<SURROUNDING_CONTEXT>
%s
</SURROUNDING_CONTEXT>
]],
      ft ~= "" and ft or "unknown",
      range:to_string(),
      range:to_text(),
      surrounding_context(range, 80)
    )
  end,

  vibe = function()
    return current_cursor_context()
      .. [[
You are a senior software engineer implementing the user's <Prompt> directly in this repository.

Engineering rules:
- Read the relevant files before editing so your changes match existing naming, structure, helpers, and error handling.
- Keep edits focused, minimal, and idiomatic. Do not refactor unrelated code or add speculative abstractions.
- Verify your changes make sense against types, imports, and callers; run targeted checks/tests if quick and appropriate.

Output rules (STRICT):
- After finishing all edits, write a concise change index into <TEMP_FILE> and end the session immediately.
- Never read <TEMP_FILE>; it is write-only output. Overwrite it once.
- Format every line in <TEMP_FILE> strictly as:
  /absolute/path/to/file.ext:lnum:col,span,short single-line description of what changed
- No markdown fences (```), no blank prose, no newlines inside a description, no commentary before or after.
- Example:
  /path/to/project/src/auth.lua:42:1,8,Validate token expiry before decoding payload
  /path/to/project/test/auth_spec.lua:19:1,12,Add test covering expired token rejection
]]
  end,

  semantic_search = function()
    return current_cursor_context()
      .. [[
You are performing a read-only codebase search for the user's <Prompt>.

Research rules:
- READ-ONLY: never modify any repository file. Only write your results to <TEMP_FILE>.
- Inspect actual files to verify every path, line number, and column before reporting it.
- Rank results from most relevant to least relevant. Return high-signal locations (typically 1-15), not noisy dumps.

Output rules (STRICT):
- Format every line in <TEMP_FILE> strictly as:
  /absolute/path/to/file.ext:lnum:col,span,concise single-line note explaining why this location matches
- Use absolute file paths, 1-based line and column numbers, and no newlines inside the note.
- Write ONLY the location lines to <TEMP_FILE>: no markdown fences (```), no headings, no commentary.
- If nothing matches, leave <TEMP_FILE> empty.
- Example:
  /path/to/project/src/router.lua:24:1,6,Registers HTTP route handlers and middleware chain
  /path/to/project/src/auth.lua:71:5,4,Rejects unauthenticated requests before dispatch
]]
  end,

  tutorial = function()
    return current_cursor_context()
      .. [[
You are writing a clear, practical technical tutorial answering the user's <Prompt>.

Rules:
- READ-ONLY: never modify any repository file. Only write the Markdown tutorial to <TEMP_FILE>.
- If the question references this codebase, read the relevant files first and ground examples in real paths and symbols.
- If the prompt includes URLs or documentation links, inspect them before writing.
- Structure cleanly: start line 1 with a Markdown `# Title`, then give the core mental model, concrete code examples, common pitfalls/edge cases, and a brief takeaway.
- Be direct and high-signal; skip conversational filler and meta-commentary.
- Write valid Markdown directly to <TEMP_FILE> (do not wrap the entire document in an outer code fence).
]]
  end,

  output_file = function()
    return [[
NEVER alter any file in the repository other than <TEMP_FILE>.
Do not deliver the final result only as conversational stdout; write the final output directly to <TEMP_FILE>.
]]
  end,

  read_tmp = function()
    return [[
Never read <TEMP_FILE>; it is strictly write-only output.
Overwrite <TEMP_FILE> once with your final output and end the session immediately.
]]
  end,

  prompt = function(user_prompt, action, name)
    name = name or "Prompt"
    return string.format(
      [[
<Instructions>
%s
</Instructions>
<%s>
%s
</%s>
]],
      action,
      name,
      user_prompt,
      name
    )
  end,
}

local prompt_settings = {
  prompts = prompts,

  tmp_file_location = function(tmp_file)
    return string.format("<TEMP_FILE>%s</TEMP_FILE>", tmp_file)
  end,

  only_tmp_file_change = function()
    return string.format("<MustObey>\n%s%s</MustObey>", prompts.output_file(), prompts.read_tmp())
  end,

  get_file_location = function(full_path, range)
    return string.format("<File>%s</File><Range>%s</Range>", full_path, range:to_string())
  end,

  -- visual_selection() already includes <SELECTION_CONTENT>, so avoid sending
  -- the selected text a second time under a misleading <FunctionText> tag.
  get_range_text = function()
    return ""
  end,
}

function M.install(_99)
  local state = _99.__get_state()
  if state then
    state.prompts = prompt_settings
  end
  package.loaded["99.prompt-settings"] = prompt_settings
end

M.settings = prompt_settings

return M
