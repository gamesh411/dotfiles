-- Save and run the current file in a reused split below, without taking focus,
-- so it can be triggered from insert mode and the output stays beside the code.
local uv_script = require("uv_script")

local M = {}

local term_buf
local last_file

-- Puzzle input next to the script: <file>.input.txt first, then input.txt.
local function input_arg(path)
  for _, candidate in ipairs({ path .. ".input.txt", vim.fs.dirname(path) .. "/input.txt" }) do
    if vim.uv.fs_stat(candidate) then
      return " " .. vim.fn.shellescape(vim.fs.basename(candidate))
    end
  end
  return ""
end

-- Each returns a command run from the file's directory.
local by_filetype = {
  python = function(path, name)
    local interpreter = uv_script.is_script(path) and "uv run " or "python3 "
    return interpreter .. name .. input_arg(path)
  end,
  cpp = function(_, name)
    return "g++ " .. name .. " && ./a.out"
  end,
  jai = function(_, name)
    return "jacket run " .. name
  end,
}

local function command_for(buf, path)
  local override = vim.b[buf].run_cmd
  if override then
    return vim.api.nvim_buf_call(buf, function()
      return vim.fn.expandcmd(override)
    end), vim.fn.getcwd()
  end

  local name = vim.fn.shellescape(vim.fs.basename(path))
  local dir = vim.fs.dirname(path)
  local build = by_filetype[vim.bo[buf].filetype]
  if build then
    return build(path, name), dir
  end
  if vim.fn.executable(path) == 1 then
    return "./" .. name, dir
  end
end

local function target_file()
  local buf = vim.api.nvim_get_current_buf()
  local path = vim.api.nvim_buf_get_name(buf)
  if vim.bo[buf].buftype == "" and path ~= "" then
    return buf, path
  end
  if last_file and vim.api.nvim_buf_is_valid(last_file) then
    return last_file, vim.api.nvim_buf_get_name(last_file)
  end
end

local function output_window()
  if term_buf and vim.api.nvim_buf_is_valid(term_buf) then
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if vim.api.nvim_win_get_buf(win) == term_buf then
        return win
      end
    end
  end
end

function M.run()
  local buf, path = target_file()
  if not buf then
    vim.notify("Run: no file to run", vim.log.levels.WARN)
    return
  end

  -- Save before computing the command so newly added/removed PEP 723 metadata
  -- affects the very first run.
  if vim.bo[buf].modified then
    local ok, err = vim.api.nvim_buf_call(buf, function()
      return pcall(vim.cmd, "silent update")
    end)
    if not ok then
      vim.notify("Run: failed to save buffer: " .. tostring(err), vim.log.levels.ERROR)
      return
    end
  end

  local cmd, cwd = command_for(buf, path)
  if not cmd then
    vim.notify(
      ("Run: no command for filetype %q; set one with :RunCmd"):format(vim.bo[buf].filetype),
      vim.log.levels.WARN
    )
    return
  end
  last_file = buf

  local win = output_window()
  local old_buf = term_buf
  term_buf = vim.api.nvim_create_buf(false, true)
  vim.b[term_buf].run_output = true
  if win then
    vim.api.nvim_win_set_buf(win, term_buf)
  else
    win = vim.api.nvim_open_win(term_buf, false, { split = "below", win = -1, height = 12 })
  end
  vim.api.nvim_win_call(win, function()
    vim.fn.jobstart(cmd, { term = true, cwd = cwd })
  end)
  vim.wo[win].number = false
  vim.wo[win].relativenumber = false

  if old_buf and vim.api.nvim_buf_is_valid(old_buf) then
    vim.api.nvim_buf_delete(old_buf, { force = true })
  end
end

-- Without an argument, shows what would run; with one, overrides it for this
-- buffer like :! would (% expands, runs from the working directory).
function M.set_command(opts)
  local buf = vim.api.nvim_get_current_buf()
  if opts.bang then
    vim.b[buf].run_cmd = nil
  elseif opts.args ~= "" then
    vim.b[buf].run_cmd = opts.args
  end
  local path = vim.api.nvim_buf_get_name(buf)
  local cmd = path ~= "" and command_for(buf, path)
  vim.notify("Run: " .. (cmd or "(no command)") .. (vim.b[buf].run_cmd and "  [override]" or ""))
end

return M
