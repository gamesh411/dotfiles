-- One session file per working directory, under stdpath("data")/sessions.
local M = {}

local function path()
  local name = vim.fn.getcwd():gsub("/", "_")
  return vim.fn.stdpath("data") .. "/sessions/" .. name .. ".vim"
end

function M.save(opts)
  opts = opts or {}
  local cwd = vim.fn.getcwd()
  if cwd == "/" or cwd == vim.env.HOME then
    if not opts.silent then
      vim.notify("Skipping session save for " .. cwd, vim.log.levels.WARN)
    end
    return
  end
  vim.fn.mkdir(vim.fs.dirname(path()), "p")
  vim.cmd("mksession! " .. vim.fn.fnameescape(path()))
  if not opts.silent then
    vim.notify("Session saved")
  end
end

function M.restore()
  if vim.fn.filereadable(path()) == 1 then
    vim.cmd("source " .. vim.fn.fnameescape(path()))
  else
    vim.notify("No session for this directory", vim.log.levels.WARN)
  end
end

return M
