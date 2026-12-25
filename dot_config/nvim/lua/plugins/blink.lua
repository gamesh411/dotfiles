local cmp = require("blink.cmp")
-- No-op when the native library for the checked-out commit already exists.
cmp.build():pwait()
cmp.setup({
  keymap = {
    preset = "enter",
    ["<CR>"] = {
      "accept",
      function()
        if cmp.is_menu_visible() then
          return false
        end
        local ok, suggest = pcall(require, "mentor.suggest")
        if ok and suggest.has() then
          return suggest.accept()
        end
      end,
      "fallback",
    },
    ["<C-e>"] = {
      "cancel",
      function()
        local ok, suggest = pcall(require, "mentor.suggest")
        if ok and suggest.has() then
          return suggest.dismiss()
        end
      end,
      "fallback",
    },
  },
  completion = {
    menu = {
      -- Popup and mentor's inline AI ghost text would obstruct each other, so the popup is manual
      -- (<C-space>) while ghost text is toggled on (<leader>mS).
      auto_show = function()
        local ok, suggest = pcall(require, "mentor.suggest")
        return not (ok and suggest.is_enabled())
      end,
    },
    -- No brackets added after accepting a function: they are typed by hand.
    accept = { auto_brackets = { enabled = false } },
  },
  sources = {
    default = { "lsp", "path", "buffer" },
    per_filetype = {
      ["99prompt"] = { "99" },
    },
    providers = {
      -- blink's own buffer fallback looks at what a source returned before fuzzy matching, so LSP
      -- items that do not match the typed text would still hide the buffer words. max_items sees
      -- the matched list instead: buffer words show only when nothing else matches.
      lsp = { fallbacks = {} },
      path = { fallbacks = {} },
      buffer = {
        max_items = function(_, items)
          for _, item in ipairs(items) do
            if item.source_id ~= "buffer" then
              return 0
            end
          end
          return #items
        end,
      },
      ["99"] = {
        name = "99",
        module = "blink.compat.source",
      },
    },
  },
  -- Insert-mode <C-s> is save, so signature help comes from here (<C-k> in the preset).
  signature = { enabled = true },
})
