local home =
	os.getenv 'HOME'

return {
	cmd = {
		'cspell-lsp',
		'--config',
		home
			.. '/.config/cspell/cspell.json',
		'--stdio',
	},
	filetypes = {
		'lua',
		'python',
		'javascript',
		'typescript',
		'markdown',
		'vimwiki',
		'gitcommit',
		'cpp',
		'c',
		'tex',
		'typst',
	},
	root_markers = {
		'.git',
		'cspell.json',
	},
}
