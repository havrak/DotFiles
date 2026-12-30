local general_settings_group = vim.api.nvim_create_augroup("GeneralSettings", { clear = true })
vim.api.nvim_create_autocmd("FileType", {
	group = general_settings_group,
	pattern = "*",
	command = "setlocal formatoptions-=c formatoptions-=r formatoptions-=o",
})

-- NOTE: `plaintex` (Vim's minimal-LaTeX filetype) is intentionally left alone;
-- the latex macros below are registered for both tex and plaintex.


vim.api.nvim_create_autocmd("FileType", {
	group = general_settings_group,
	pattern = "mail",
	command = "setlocal textwidth=0",
})

local no_strip_fts = { markdown = true }

vim.api.nvim_create_autocmd("BufWritePre", {
	group = general_settings_group,
	callback = function()
		if no_strip_fts[vim.bo.filetype] then
			return
		end
		local view = vim.fn.winsaveview()
		vim.cmd([[keeppatterns %s/\s\+$//e]])
		vim.fn.winrestview(view)
	end,
})

vim.api.nvim_create_autocmd("InsertEnter", {
	group = general_settings_group,
	command = "normal! zz",
})

vim.api.nvim_create_autocmd("VimLeavePre", {
	group = general_settings_group,
	callback = function()
		local fname = vim.api.nvim_buf_get_name(0)
		if fname == "" or vim.bo.filetype ~= "tex" then
			return
		end
		require("functions.texclear").clear(fname)
	end,
})

vim.api.nvim_create_autocmd("FileType", {
	group = general_settings_group,
	pattern = { "typst" },
	callback = function(args)
		vim.bo[args.buf].commentstring = "// %s"
		vim.keymap.set('n', '<leader>P', function()
			vim.cmd('TypstPreview')
		end, { silent = true })
	end,
})

-- Tell kitty when this window is running neovim, so kitty.conf can unmap
-- Ctrl+Shift+PageUp/Down (its scroll bindings) only while nvim has focus.
-- See `--when-focus-on var:in_editor` in kitty.conf.
vim.api.nvim_create_autocmd({ "VimEnter", "VimResume", "UIEnter" }, {
	group = general_settings_group,
	callback = function()
		if vim.env.TERM and vim.env.TERM:match("kitty") then
			vim.api.nvim_ui_send("\x1b]1337;SetUserVar=in_editor=MQ==\7")
		end
	end,
})
vim.api.nvim_create_autocmd({ "VimLeave", "VimSuspend" }, {
	group = general_settings_group,
	callback = function()
		if vim.env.TERM and vim.env.TERM:match("kitty") then
			vim.api.nvim_ui_send("\x1b]1337;SetUserVar=in_editor\7")
		end
	end,
})

local format_group = vim.api.nvim_create_augroup("SchemaFormatter", { clear = true })

vim.api.nvim_create_autocmd("BufReadPost", {
  group = format_group,
  pattern = "*/parsing-schemas/*.json",
  callback = function()
    local current_file_dir = vim.fn.expand("<afile>:p:h")
    local formatter_script = current_file_dir .. "/format_schema.py"

    vim.keymap.set("n", "F", function()
      if vim.fn.executable(formatter_script) == 1 then
        local cursor_pos = vim.api.nvim_win_get_cursor(0)

        vim.cmd("%!" .. vim.fn.shellescape(formatter_script))

        pcall(vim.api.nvim_win_set_cursor, 0, cursor_pos)
      else
        vim.notify("Formatter script not found or not executable at: " .. formatter_script, vim.log.levels.ERROR)
      end
    end, { buffer = true, silent = true, desc = "Format custom parsing schema JSON" })
  end,
})

