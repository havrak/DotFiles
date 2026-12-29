local M = {
	"stevearc/conform.nvim",
	event = "VeryLazy",
	cmd = { "ConformInfo" },
}

-- stylua: only build flags when the project has no stylua/editorconfig config of its own
local function stylua_args(_, ctx)
	local buf = ctx.buf
	local cwd = vim.fn.getcwd():gsub("/lua$", "")
	for _, f in ipairs({ "/.stylua.toml", "/stylua.toml" }) do
		if vim.fn.filereadable(cwd .. f) == 1 then
			return {}
		end
	end
	if vim.b[buf].editorconfig and next(vim.b[buf].editorconfig) ~= nil then
		return {}
	end
	return {
		"--column-width=" .. vim.bo[buf].textwidth,
		"--indent-type=" .. (vim.bo[buf].expandtab and "Spaces" or "Tabs"),
		"--indent-width=" .. vim.bo[buf].shiftwidth,
		"--quote-style=AutoPreferSingle",
		"--collapse-simple-statement=Always",
		"--call-parentheses=None",
	}
end

local function shfmt_args(_, ctx)
	if vim.b[ctx.buf].editorconfig and next(vim.b[ctx.buf].editorconfig) ~= nil then
		return {}
	end
	return { "-ci", "-s", "-i", tostring(vim.bo[ctx.buf].expandtab and vim.bo[ctx.buf].tabstop or 0) }
end

local function prettier_args(_, ctx)
	local buf = ctx.buf
	return {
		"--print-width",
		tostring(vim.bo[buf].textwidth),
		"--tab-width",
		tostring(vim.bo[buf].tabstop),
		"--prose-wrap=always",
		"--no-bracket-spacing",
		"--single-quote",
		vim.bo[buf].expandtab and "--no-semi" or "--use-tabs",
	}
end

local function clang_args(_, ctx)
	local buf = ctx.buf
	local cwd = vim.fn.getcwd()
	if vim.fn.filereadable(cwd .. "/.clang-format") == 1 or vim.fn.filereadable(cwd .. "/_clang-format") == 1 then
		return { "--style", "file" }
	end
	return {
		"--style",
		string.format(
			[[{
AllowAllParametersOfDeclarationOnNextLine: true,
AllowShortIfStatementsOnASingleLine: "AllIfsAndElse",
AllowShortLambdasOnASingleLine: "All",
AllowShortLoopsOnASingleLine: true,
AllowShortBlocksOnASingleLine: "Empty",
AllowShortCaseLabelsOnASingleLine: true,
AllowShortEnumsOnASingleLine: false,
AllowShortFunctionsOnASingleLine: "Inline",
AlignOperands: "DontAlign",
AlignAfterOpenBracket: "BlockIndent",
AlignConsecutiveAssignments: "AcrossEmptyLines",
BreakBeforeBraces: "Attach",
IndentCaseBlocks: false,
IndentCaseLabels: true,
SortJavaStaticImport: "After",
SpaceAfterCStyleCast: true,
JavaImportGroups: [ "java" ],
IndentWidth: %d, ContinuationIndentWidth: %d, TabWidth: %d, UseTab: %s, ColumnLimit: %d}]],
			vim.bo[buf].shiftwidth,
			vim.bo[buf].shiftwidth,
			vim.bo[buf].tabstop,
			vim.bo[buf].expandtab and "Never" or "ForIndentation",
			vim.bo[buf].textwidth
		),
	}
end

function M.config()
	require("conform").setup({
		-- F falls back to LSP formatting for filetypes without an explicit formatter
		default_format_opts = { lsp_format = "fallback" },
		formatters_by_ft = {
			lua = { "stylua" },
			sh = { "shfmt" },
			bash = { "shfmt" },
			c = { "clang_format" },
			cpp = { "clang_format" },
			java = { "clang_format" },
			python = { "black" },
			markdown = { "prettier" },
			json = { "prettier" },
			json5 = { "prettier" },
			jsonc = { "prettier" },
			yaml = { "prettier" },
			javascript = { "prettier" },
			vue = { "prettier" },
			tex = { "latexindent" },
			plaintex = { "latexindent" },
			-- tinymist (LSP) formats the document, then the script re-aligns the
			-- #table(...) calls typstyle had reflowed into columns of one cell
			typst = { "typst_table_format", lsp_format = "first" },
		},
		formatters = {
			stylua = { append_args = stylua_args },
			shfmt = { append_args = shfmt_args },
			prettier = {
				-- eslint owns javascript formatting when it is attached
				condition = function(_, ctx)
					return #(vim.lsp.get_clients({ bufnr = ctx.buf, name = "eslint" })) == 0
				end,
				append_args = prettier_args,
			},
			clang_format = { append_args = clang_args },
			latexindent = {
				prepend_args = {
					"--logfile=/dev/null",
					"--local=" .. (os.getenv("HOME") or "") .. "/.config/latexindent/config.yaml",
				},
			},
			typst_table_format = {
				command = (os.getenv("HOME") or "") .. "/bin/scripts/tools/typst-table-format",
				args = { "--stdin" },
				stdin = true,
			},
		},
	})
end

return M
