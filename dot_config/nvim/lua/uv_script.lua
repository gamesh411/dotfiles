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
  if vim.fn.executable("uv") ~= 1 then
    return callback(nil, "uv executable not found on PATH")
  end
  local ok_sync, err_sync = pcall(
    vim.system,
    { "uv", "sync", "--quiet", "--script", path },
    { text = true },
    function(sync)
      if sync.code ~= 0 then
        return callback(nil, sync.stderr or ("uv sync exited " .. tostring(sync.code)))
      end
      local ok_find, err_find = pcall(
        vim.system,
        { "uv", "python", "find", "--script", path },
        { text = true },
        function(find)
          if find.code ~= 0 then
            return callback(nil, find.stderr or ("uv python find exited " .. tostring(find.code)))
          end
          callback(vim.trim(find.stdout))
        end
      )
      if not ok_find then
        callback(nil, tostring(err_find))
      end
    end
  )
  if not ok_sync then
    callback(nil, tostring(err_sync))
  end
end

return M
