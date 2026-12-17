-- Lazy-loaded Telescope setup and keymaps (loads telescope + fzf on first picker).
local configured = false

local function get_targets(picker)
  local scroller = require("telescope.pickers.scroller")
  local wininfo = vim.fn.getwininfo(picker.results_win)[1]
  if not wininfo then
    return {}
  end
  local num_results = picker.manager:num_results()
  if num_results == 0 then
    return {}
  end
  local top = scroller.top(picker.sorting_strategy, picker.max_results, num_results)
  local visible_count = math.min(picker.max_results, num_results)
  -- Convert 0-based result rows [top, top + visible_count - 1] to 1-based buffer lines
  -- and intersect with the window's visible line range.
  local first_lnum = math.max(top + 1, wininfo.topline)
  local last_lnum = math.min(top + visible_count, wininfo.botline)
  if last_lnum < first_lnum then
    return {}
  end
  local targets = {}
  if picker.sorting_strategy == "ascending" then
    for lnum = first_lnum, last_lnum do
      table.insert(targets, { wininfo = wininfo, pos = { lnum, 1 } })
    end
  else
    for lnum = last_lnum, first_lnum, -1 do
      table.insert(targets, { wininfo = wininfo, pos = { lnum, 1 } })
    end
  end
  return targets
end

local function pick_with_leap(buf)
  local picker = require("telescope.actions.state").get_current_picker(buf)
  require("leap").leap({
    targets = get_targets(picker),
    action = function(target)
      picker:set_selection(target.pos[1] - 1)
      require("telescope.actions").select_default(buf)
    end,
  })
end

local function ensure_telescope()
  if not configured then
    local telescope = require("telescope")
    telescope.setup({
      defaults = {
        mappings = {
          i = { ["<a-o>"] = pick_with_leap },
        },
      },
    })
    pcall(telescope.load_extension, "fzf")
    configured = true
  end
  return require("telescope.builtin")
end

local function picker(name)
  return function()
    ensure_telescope()[name]()
  end
end

local map = vim.keymap.set
map("n", "<leader>ff", picker("find_files"), { desc = "Find files" })
map("n", "<leader>fg", picker("live_grep"), { desc = "Live grep" })
map("n", "<leader>fs", picker("grep_string"), { desc = "Grep word under cursor" })
map("n", "<leader>fb", picker("buffers"), { desc = "Buffers" })
map("n", "<leader>fh", picker("help_tags"), { desc = "Help tags" })
map("n", "<leader>fr", picker("oldfiles"), { desc = "Recent files" })
map("n", "<leader>fd", picker("diagnostics"), { desc = "Diagnostics" })
map("n", "<leader>fu", function()
  vim.cmd.packadd("nvim.undotree")
  require("undotree").open()
end, { desc = "Undo tree" })
map("n", "<leader>/", picker("current_buffer_fuzzy_find"), { desc = "Fuzzy find in buffer" })
map("n", "<leader>fS", picker("lsp_document_symbols"), { desc = "Document symbols" })
map("n", "<leader>fw", picker("lsp_dynamic_workspace_symbols"), { desc = "Workspace symbols" })
map("n", "<leader>ft", picker("treesitter"), { desc = "Treesitter symbols" })
map("n", "<leader>fc", picker("commands"), { desc = "Commands" })
map("n", "<leader>fk", picker("keymaps"), { desc = "Keymaps" })
map("n", "<leader>f.", picker("resume"), { desc = "Resume last picker" })
