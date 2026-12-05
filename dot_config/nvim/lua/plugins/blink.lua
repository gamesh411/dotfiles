local cmp = require("blink.cmp")
-- No-op when the native library for the checked-out commit already exists.
cmp.build():pwait()
cmp.setup({
  keymap = { preset = "enter" },
  sources = {
    default = { "lsp", "path", "buffer" },
  },
  -- Insert-mode <C-s> is save, so signature help comes from here (<C-k> in the preset).
  signature = { enabled = true },
})
