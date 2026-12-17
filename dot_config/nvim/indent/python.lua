-- Neovim's built-in indent/python.vim defaults to double-shiftwidth hanging indents (8 spaces),
-- aligns closing brackets with the last item, relies on regex synstack() which is empty under
-- Treesitter, and falls back to column 0 when opening a line after a blank line.
if vim.b.did_indent then
  return
end
vim.b.did_indent = true

vim.bo.lisp = false
vim.bo.cindent = false
vim.bo.smartindent = false
vim.bo.autoindent = true
vim.bo.indentexpr = "v:lua.require'python_indent'.indent()"
-- Dedent immediately on elif/except/finally, and on `:` for else:/case ...:; omit 0# so
-- typing a comment never snaps to column 0.
vim.bo.indentkeys = "0),0],0},!^F,o,O,<:>,=elif,=except,=finally"
vim.b.undo_indent = "setlocal lisp< cindent< smartindent< autoindent< indentexpr< indentkeys<"
