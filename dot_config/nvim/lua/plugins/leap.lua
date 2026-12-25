local leap = require("leap")

-- Core motions
vim.keymap.set({ "n", "x", "o" }, "s", "<Plug>(leap)")
vim.keymap.set("n", "S", "<Plug>(leap-from-window)")

vim.keymap.set("x", "x", function()
  require("leap").visit({ jumper = false })
end, { desc = "Exchange regions" })
-- Exchange 2 arguments
vim.keymap.set("n", "X", function()
  vim.cmd("normal viayf,wviapF,bviap")
end, { desc = "Exchange arguments" })

-- Remote operations
vim.keymap.set({ "n", "o", "x" }, "gs", "<Plug>(leap-visit)")
vim.keymap.set({ "o" }, "rr", "<Plug>(leap-visit-line)")

-- Auto-paste after yank remote
vim.api.nvim_create_autocmd("User", {
  pattern = "VisitDone",
  group = vim.api.nvim_create_augroup("LeapVisit", {}),
  callback = function(event)
    local started_from_visual = event.data.mode:match("^[vV\22]")
    if (vim.v.operator == "y" or started_from_visual) and event.data.register:match('[+"]') then
      vim.cmd("normal! p")
    end
  end,
})

-- Treesitter parent node selection
vim.keymap.set({ "x", "o" }, "an", function()
  require("leap.treesitter").select({
    opts = require("leap.user").with_traversal_keys("n", "N"),
  })
end)

-- Preview filter: reduce visual noise
leap.opts.preview = function(ch0, ch1, ch2)
  return not (ch1:match("%s") or (ch0:match("%a") and ch1:match("%a") and ch2:match("%a")))
end

-- Traversal keys: repeat previous search with <cr>/<bs>
do
  local clever = require("leap.user").with_traversal_keys
  vim.keymap.set({ "n", "x", "o" }, "<cr>", function()
    if vim.fn.mode() == "n" and vim.bo.buftype == "" and vim.bo.modifiable then
      local ok, suggest = pcall(require, "mentor.suggest")
      if ok and suggest.has() then
        suggest.accept()
        return
      end
    end
    leap.leap({
      ["repeat"] = true,
      opts = clever("<cr>", "<bs>"),
    })
  end)
  vim.keymap.set({ "n", "x", "o" }, "<bs>", function()
    leap.leap({
      ["repeat"] = true,
      opts = clever("<bs>", "<cr>"),
      backward = true,
    })
  end)
end

-- Remote with native search (off-screen targets)
vim.keymap.set({ "n", "o" }, "g/", function()
  require("leap.remote").action({ jumper = "/" })
end)
vim.keymap.set({ "n", "o" }, "g?", function()
  require("leap.remote").action({ jumper = "?" })
end)

-- Search integration: label visible matches after / or ?
vim.api.nvim_create_autocmd("CmdlineLeave", {
  group = vim.api.nvim_create_augroup("LeapOnSearch", {}),
  callback = function()
    local ev = vim.v.event
    local is_search_cmd = (ev.cmdtype == "/") or (ev.cmdtype == "?")
    if not is_search_cmd or ev.abort then
      return
    end
    vim.schedule(function()
      local win = vim.api.nvim_get_current_win()
      if vim.api.nvim_win_get_config(win).relative ~= "" or vim.bo.buftype ~= "" then
        return
      end
      local ok, sc = pcall(vim.fn.searchcount)
      if not ok or type(sc) ~= "table" or (sc.total or 0) <= 1 then
        return
      end
      local labels = leap.opts.safe_labels:gsub("[nN]", "")
      local vim_opts = { ["wo.conceallevel"] = vim.wo.conceallevel }
      pcall(leap.leap, {
        pattern = vim.fn.getreg("/"),
        windows = { win },
        opts = { safe_labels = "", labels = labels, vim_opts = vim_opts },
      })
    end)
  end,
})

-- Jump to lines
vim.keymap.set({ "n", "x", "o" }, "|", function()
  local line = vim.fn.line(".")
  local top, bot = math.max(1, line - 3), line + 3
  leap.leap({
    pattern = "\\v(%<" .. top .. "l|%>" .. bot .. "l)$",
    windows = { vim.fn.win_getid() },
    opts = { safe_labels = "" },
  })
end)
