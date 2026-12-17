local M =
	{
		'nvim-lualine/lualine.nvim',
		lazy = false,
	}

function M.config()
	require(
		'lualine'
	).setup {
		options = {
			theme = 'gruvbox',
			icons_enabled = false, -- no devicons installed
			globalstatus = true,
			section_separators = {
				left = '',
				right = '',
			},
			component_separators = {
				left = '',
				right = '',
			},
		},
		sections = {
			lualine_x = {
				'encoding',
				'fileformat',
				'filetype',
			},
		},
		-- one entry per listed buffer: index + name, index matches the F-key jumps
		tabline = {
			lualine_a = {
				{
					'buffers',
					mode = 2, -- name + buffer index
					show_filename_only = true,
					show_modified_status = true,
				},
			},
		},
		extensions = {
			'quickfix',
		},
	}
end

return M
