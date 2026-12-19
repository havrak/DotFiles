require "settings"

vim.loader.enable()

local lazypath = vim.fn.stdpath 'data' .. '/lazy/lazy.nvim'
if not vim.uv.fs_stat(lazypath) then
  vim.system({
    'git',
    'clone',
    '--filter=blob:none',
    'https://github.com/folke/lazy.nvim.git',
    '--branch=stable', -- latest stable release
    lazypath,
  }, { text = true }):wait()
end
vim.opt.rtp:prepend(lazypath)

require "autocommands"
require "commands"
require "macros"
require "keymappings"

require'lazy'.setup {
	change_detection = { enabled = false },
	defaults = {lazy = true},
	lockfile = vim.fn.stdpath("state") .. "/lazy-lock.json",
	performance = {
		rtp = {
			disabled_plugins = {
				"gzip",
				"matchit",
				-- "matchparen",
				"netrwPlugin",
				"tarPlugin",
				"tohtml",
				"tutor",
				"zipPlugin",
			},
		},
	},
	readme = { enabled = false },
	spec = 'plugins',
}


