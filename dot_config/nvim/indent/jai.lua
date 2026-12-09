-- jacket.nvim's ftplugin indents Jai with 'cindent', which reads declarations such as `x: int`
-- and `x := 1` as C goto labels: the next line lines up after the colon, and typing `:` sends
-- the line to column 0.
if vim.b.did_indent then
  return
end
vim.b.did_indent = true

vim.bo.cindent = false
vim.bo.smartindent = false
vim.bo.indentexpr = "v:lua.require'jai_indent'.indent()"
-- No `:` or `0#`: neither changes where a Jai line belongs.
vim.bo.indentkeys = "0{,0},0),0],!^F,o,O,e,0=case"
vim.b.undo_indent = "setlocal cindent< smartindent< indentexpr< indentkeys<"
