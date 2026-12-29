local M =
	{
		'nvim-lualine/lualine.nvim',
		lazy = false,
	}

function M.config()
	-- The stock buffers component appends a fake entry for the current buffer
	-- whenever that buffer isn't buflisted (the snacks explorer is a scratch
	-- buffer), which shows up as a spurious "[No Name]" tab while it is focused.
	-- Subclass it so an unlisted current buffer is drawn as the previous real
	-- buffer highlighted instead of adding a new entry.
	local Buffers = require("lualine.components.buffers"):extend()
	local Buffer = require("lualine.components.buffers.buffer"):extend()

	-- bufnr to treat as current while drawing the tabline
	local pretend

	function Buffer:is_current()
		if pretend then
			return self.bufnr == pretend
		end
		return self.bufnr == vim.api.nvim_get_current_buf()
	end

	function Buffers:new_buffer(bufnr, buf_index)
		bufnr = bufnr or vim.api.nvim_get_current_buf()
		buf_index = buf_index or ""
		return Buffer:new {
			bufnr = bufnr,
			buf_index = buf_index,
			options = self.options,
			highlights = self.highlights,
		}
	end

	function Buffers:init(options)
		-- parent only builds self.highlights for this component_name
		options.component_name = "buffers"
		Buffers.super.init(self, options)
	end

	function Buffers:update_status()
		local function listed(b)
			return vim.fn.buflisted(b) ~= 0 and vim.bo[b].buftype ~= "quickfix"
		end
		pretend = nil
		if not listed(vim.api.nvim_get_current_buf()) then
			local alt = vim.fn.bufnr("#")
			if alt > 0 and listed(alt) then
				pretend = alt
			else
				for b = 1, vim.fn.bufnr("$") do
					if listed(b) then
						pretend = b
					end
				end
			end
		end
		local status = Buffers.super.update_status(self)
		pretend = nil
		return status
	end

	-- Order the entries by the user-owned order in functions.buforder, so the
	-- tab bar, the F-key jumps and Ctrl+PageUp/Down all agree after a reorder.
	-- (Parent builds it from bufnr() order, which cannot be changed.)
	function Buffers:buffers()
		local buffers = {}
		Buffers.bufpos2nr = {}
		for _, b in ipairs(require("functions.buforder").list()) do
			buffers[#buffers + 1] = self:new_buffer(b, #buffers + 1)
			Buffers.bufpos2nr[#buffers] = b
		end
		return buffers
	end

	require(
		'lualine'
	).setup {
		options = {
			theme = 'gruvbox',
			icons_enabled = true,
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
					Buffers, -- 'buffers' with the scratch-buffer guard above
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
