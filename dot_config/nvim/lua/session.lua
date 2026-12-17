-- One session file per working directory, under stdpath("data")/sessions.
local M = {}

local EPHEMERAL_FT = {
  gitcommit = true,
  gitrebase = true,
  svn = true,
  hgcommit = true,
}

local function session_path()
  local norm = vim.fs.normalize(vim.fn.getcwd())
  -- Reversible escaping prevents collisions such as `/a_b/c` vs `/a/b_c`.
  local name = norm:gsub("%%", "%%25"):gsub("/", "%%2F")
  return vim.fn.stdpath("data") .. "/sessions/" .. name .. ".vim"
end

local function legacy_session_path()
  local name = vim.fn.getcwd():gsub("/", "_")
  return vim.fn.stdpath("data") .. "/sessions/" .. name .. ".vim"
end

local function is_skipped_dir(cwd)
  local norm = vim.fs.normalize(cwd)
  local home = vim.env.HOME and vim.fs.normalize(vim.env.HOME) or nil
  return norm == "/"
    or norm == home
    or norm == "/tmp"
    or norm == "/private/tmp"
    or vim.startswith(norm, "/tmp/")
    or vim.startswith(norm, "/private/tmp/")
end

local function has_real_file_buffer()
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if
      vim.api.nvim_buf_is_loaded(buf)
      and vim.bo[buf].buftype == ""
      and vim.api.nvim_buf_get_name(buf) ~= ""
      and not EPHEMERAL_FT[vim.bo[buf].filetype]
    then
      return true
    end
  end
  return false
end

function M.save(opts)
  opts = opts or {}
  local cwd = vim.fn.getcwd()
  if is_skipped_dir(cwd) then
    if not opts.silent then
      vim.notify("Skipping session save for " .. cwd, vim.log.levels.WARN)
    end
    return
  end
  if opts.silent and not has_real_file_buffer() then
    return
  end
  local p = session_path()
  vim.fn.mkdir(vim.fs.dirname(p), "p")
  vim.cmd("mksession! " .. vim.fn.fnameescape(p))
  if not opts.silent then
    vim.notify("Session saved")
  end
end

function M.restore()
  local p = session_path()
  if vim.fn.filereadable(p) ~= 1 then
    p = legacy_session_path()
  end
  if vim.fn.filereadable(p) == 1 then
    vim.cmd("source " .. vim.fn.fnameescape(p))
  else
    vim.notify("No session for this directory", vim.log.levels.WARN)
  end
end

return M
