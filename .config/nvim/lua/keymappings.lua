vim.keymap.set({ 'n', 'v' }, '<Space>', '<Nop>', { silent = true })

-- Remap for dealing with word wrap
vim.keymap.set('n', '<Up>', "v:count == 0 ? 'gk' : 'k'", { expr = true, silent = true })
vim.keymap.set('n', '<Down>', "v:count == 0 ? 'gj' : 'j'", { expr = true, silent = true })


-- Diagnostic keymaps
vim.keymap.set('n', '[d', function() vim.diagnostic.jump({ count = -1 }) end, { desc = 'Go to previous diagnostic message' })
vim.keymap.set('n', ']d', function() vim.diagnostic.jump({ count = 1 }) end, { desc = 'Go to next diagnostic message' })
vim.keymap.set('n', '<leader>e', vim.diagnostic.open_float, { desc = 'Open floating diagnostic message' })
vim.keymap.set('n', '<leader>q', vim.diagnostic.setloclist, { desc = 'Open diagnostics list' })

-- Fix indenting visual blocks
vim.keymap.set('v', '<', '<gv', { silent = true })
vim.keymap.set('v', '>', '>gv', { silent = true })
vim.keymap.set('v', '?', '<gv', { silent = true })


-- Binding to get to TERMINAL mode
vim.keymap.set('n', ';', ':', { silent = true })
vim.keymap.set('n', 'ů', ':', { silent = true })

-- Shortcuts for navigation
vim.keymap.set('n', '<C-Left>', '<C-w>h', { silent = true })
vim.keymap.set('n', '<C-Down>', '<C-w>j', { silent = true })
vim.keymap.set('n', '<C-Up>', '<C-w>k', { silent = true })
vim.keymap.set('n', '<C-Right>', '<C-w>l', { silent = true })

-- Shortcuts for resizing windows
vim.keymap.set('n', '<C-h>', '<Cmd>vertical resize -5<CR>', {silent = true })
vim.keymap.set('n', '<C-j>', '<Cmd>resize +5<CR>', { silent = true })
vim.keymap.set('n', '<C-k>', '<Cmd>resize -5<CR>', { silent = true })
vim.keymap.set('n', '<C-l>', '<Cmd>vertical resize +5<CR>', { silent = true })

-- Working with buffers
vim.keymap.set('n', 'gt', function() require('functions.buforder').jump(1) end, { silent = true, desc = 'Next tab (tab-bar order)' })
vim.keymap.set('n', 'gT', function() require('functions.buforder').jump(-1) end, { silent = true, desc = 'Previous tab (tab-bar order)' })
vim.keymap.set("n", "Q", function()
  local listed = vim.tbl_filter(function(b) return vim.bo[b].buflisted end, vim.api.nvim_list_bufs())
  if #listed <= 1 then
    vim.cmd("quit")          -- bclose's "last buffer → quit" behavior
  else
    Snacks.bufdelete()       -- keep window layout, switch to previous buffer
  end
end, { desc = "Close this buffer only (quit if last)" })

-- Replace selected text
vim.keymap.set('n', 'S', ':%s///g<Left><Left>')
vim.keymap.set('x', 'S', ':s///g<Left><Left>')

-- Compile document
vim.keymap.set('n', '<leader>c', function()
	vim.cmd('w!')
	vim.cmd('!compiler %')
end, { silent = true })

-- autocmd BufEnter *.wiki nnoremap <leader>c :Vimwiki2HTML<CR>
vim.keymap.set('n', '<leader>p', function()
	require('functions.opout').open()
end, { silent = true })

-- Navigating with guides
vim.keymap.set({'i', 'n', 'v'}, '<C-w>', '<Esc>/<++><Enter>"_c4l')

vim.keymap.set('n', '<leader><F6>',  '<Cmd>TagbarToggle<CR>', {silent = true})
vim.keymap.set('n', 'F', function()
  require('conform').format({ async = true })
end, { silent = true, desc = 'Format buffer (conform, LSP fallback)' })

-- Jump between listed buffers with F-keys (numbering matches the lualine tabline)
local function buffer_jump(idx)
  -- tab-bar order, same list the lualine tabline draws
  local target = require('functions.buforder').list()[idx]
  if target then
    vim.cmd('buffer ' .. target)
  end
end

for i = 1, 10 do
  vim.keymap.set('n', '<F' .. i .. '>', function() buffer_jump(i) end, { desc = 'Go to buffer ' .. i })
end
vim.keymap.set('n', '<F11>', function() require('functions.buforder').jump(-1) end, { silent = true, desc = 'Previous tab' })
vim.keymap.set('n', '<F12>', function() require('functions.buforder').jump(1) end, { silent = true, desc = 'Next tab' })

-- Tab bar: jump (Ctrl+PageUp/Down) and reorder (Ctrl+Shift+PageUp/Down)
vim.keymap.set('n', '<C-PageUp>', function() require('functions.buforder').jump(-1) end,
  { silent = true, desc = 'Previous tab' })
vim.keymap.set('n', '<C-PageDown>', function() require('functions.buforder').jump(1) end,
  { silent = true, desc = 'Next tab' })
vim.keymap.set('n', '<C-S-PageUp>', function() require('functions.buforder').move_current(-1) end,
  { silent = true, desc = 'Move tab left' })
vim.keymap.set('n', '<C-S-PageDown>', function() require('functions.buforder').move_current(1) end,
  { silent = true, desc = 'Move tab right' })

