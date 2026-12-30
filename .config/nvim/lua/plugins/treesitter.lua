local M = {
	"nvim-treesitter/nvim-treesitter",
	build = ":TSUpdate",
	event = "VeryLazy",
}

function M.config()
	require("nvim-treesitter.configs").setup({
		ensure_installed = {
			"bash",
			"bibtex",
			"c",
			"cpp",
			"css",
			"gitcommit",
			"html",
			"java",
			"json",
			"javascript",
			"latex",
			"lua",
			"markdown",
			"markdown_inline",
			"python",
			"regex",
			"rust",
			"vim",
			"yaml",
		},
		highlight = {
			enable = true, -- false will disable the whole extension
		},
	})
	vim.cmd("hi WARN	term=bold guibg=#B71C1C guifg=white		ctermbg=red ctermfg=white")
	vim.cmd("hi TODO	term=bold guibg=#283593 guifg=white  ctermbg=blue	ctermfg=white")
	vim.cmd("hi INFO	term=bold	guibg=#33691E guifg=white ctermbg=green ctermfg=white")
	vim.cmd("hi COOL	term=bold guibg=#2196F3 guifg=white  ctermbg=blue	ctermfg=white")
	vim.cmd("hi FAV		term=bold	guibg=#EC407A guifg=white ctermbg=red ctermfg=white")

	-- our own match IDs, tracked per window, so we never clear matches added by
	-- plugins / the user (vim.fn.clearmatches() would wipe all of them)
	local match_ids = {}

	local function setup_highlights()
		local win = vim.api.nvim_get_current_win()
		for _, id in ipairs(match_ids[win] or {}) do
			pcall(vim.fn.matchdelete, id)
		end
		match_ids[win] = {}
		local function add(group, pattern)
			local id = vim.fn.matchadd(group, pattern)
			if id > 0 then
				table.insert(match_ids[win], id)
			end
		end
		-- word-anchored so e.g. "WARN" does not hit "WARNING" or "TODOS"
		add("WARN", [[\<\(OUTDATED\|DELETE\|WARN\)\>]])
		add("INFO", [[\<\(INFO\|OPTIONAL\|DONE\)\>]])
		add("TODO", [[\<TODO\>]])
		add("COOL", [[\<COOL\>]])
		add("FAV", [[\<\(FAV\|LGTM\)\>]])
	end

	setup_highlights()

	local highlight_group = vim.api.nvim_create_augroup("Highlights", { clear = true })

	vim.api.nvim_create_autocmd("WinEnter", {
		group = highlight_group,
		callback = function()
			setup_highlights()
		end,
	})

	-- Folds
	-- vim.o.foldmethod = 'indent'
	-- -- vim.opt.foldexpr = "v:lua.vim.treesitter.foldexpr()"
	-- vim.o.foldcolumn = '1'
	-- --
	-- vim.cmd("silent! loadview"); -- again command needs to be called outside of autogroup to affect first file
	--
	-- local fold_group = vim.api.nvim_create_augroup("Folds", {clear = true})
	-- --
	-- vim.api.nvim_create_autocmd("BufWinEnter", {
	-- 	group = fold_group,
	-- 	pattern = "*.*",
	-- 	command = "silent! loadview",
	-- })
	--
	-- vim.api.nvim_create_autocmd("BufWinLeave", {
	-- 	group = fold_group,
	-- 	pattern = "*.*",
	-- 	command = "mkview",
	-- })
end
return M
