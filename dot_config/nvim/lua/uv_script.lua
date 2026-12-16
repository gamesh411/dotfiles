-- PEP 723 scripts (`# /// script` blocks) run through uv, which keeps their
-- dependencies in a per-script environment rather than a project venv.
local M = {}

function M.is_script(path)
  if vim.fn.filereadable(path) == 0 then
    return false
  end
  return vim.iter(vim.fn.readfile(path, "", 20)):any(function(line)
    return line:match("^# /// script") ~= nil
  end)
end

-- Calls back with the script environment's interpreter, creating or updating the
-- environment first so a fresh script resolves its imports without a prior `uv run`.
function M.python(path, callback)
  vim.system({ "uv", "sync", "--quiet", "--script", path }, { text = true }, function(sync)
    if sync.code ~= 0 then
      return callback(nil, sync.stderr)
    end
    vim.system({ "uv", "python", "find", "--script", path }, { text = true }, function(find)
      if find.code ~= 0 then
        return callback(nil, find.stderr)
      end
      callback(vim.trim(find.stdout))
    end)
  end)
end

return M
