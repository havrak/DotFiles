local M = {}
vim.diagnostic.config({
	virtual_text = false,
	underline = true,
	update_in_insert = false,
	severity_sort = true,
	signs = {
		text = {
			[vim.diagnostic.severity.ERROR] = "",
			[vim.diagnostic.severity.WARN] = "",
			[vim.diagnostic.severity.HINT] = "",
			[vim.diagnostic.severity.INFO] = "",
		},
	},
	float = { focusable = false, border = "rounded", source = "if_many" },
})

vim.lsp.config(
	"*",
	{ capabilities = require("cmp_nvim_lsp").default_capabilities() }
	-- { textDocument = { foldingRange = { dynamicRegistration = false, lineFoldingOnly = true } } }
)

local function setup(server, opts)
	opts = type(opts) == "table" and opts or require("mylsp." .. (opts or server))

	local on_attach = opts.on_attach
	opts.on_attach = function(client, bufnr)
		vim.bo[bufnr].formatoptions = "tcqjl1"
		-- custom settings for dynamic capability override

		-- if client.name == "tinymist" then
		-- 		vim.diagnostic.config({ update_in_insert = false }, bufnr)
		-- end

		if client.server_capabilities.documentFormattingProvider then
			client.server_capabilities.documentFormattingProvider = opts.format ~= false
		end
		if opts.setCwd ~= false then
			local bname = vim.api.nvim_buf_get_name(bufnr)
			for _, ws in ipairs(client.config.workspace_folders or {}) do
				ws = ws.name
				if ws and bname:sub(1, #ws) == ws then
					vim.b[bufnr].cwd = ws
					vim.api.nvim_set_current_dir(ws)
					break
				end
			end
		end

		if on_attach then
			on_attach(client, bufnr)
		end
	end

	if opts.root_markers then
		local default_config = vim.lsp.config[server]
		if default_config and default_config.root_markers then
			vim.list_extend(opts.root_markers, default_config.root_markers)
		end
	end
	opts = vim.tbl_deep_extend("keep", opts, vim.lsp.config[server])
	vim.lsp.config(server, opts)
	vim.lsp.enable(server)
	return opts
end
M.setup = setup

setup("bashls")
setup("pyright")
setup("jsonls")
setup("clangd")
setup("cspell_ls")
setup("lua_ls")
setup("ts_ls")
setup("tinymist")

-- Lsp diagnostic
vim.keymap.set("n", "<C-d>", vim.diagnostic.open_float)
vim.keymap.set("i", "<A-d>s", vim.diagnostic.open_float)
vim.keymap.set("n", "[g", function()
	vim.diagnostic.jump({ count = -1, float = true })
end)
vim.keymap.set("n", "]g", function()
	vim.diagnostic.jump({ count = 1, float = true })
end)
-- LSP pickers (gd, gD, gr, gy, gI, ...) live in ../plugins/snacks.lua
vim.keymap.set({ "n", "i" }, "<A-i>", function()
	vim.lsp.buf.hover({ border = "rounded" })
end)
vim.keymap.set("i", "<A-I>", function()
	vim.lsp.inlay_hint.enable(not vim.lsp.inlay_hint.is_enabled())
end)
-- normal-mode only: in insert mode <C-i> is <Tab>, <C-a> inserts last-inserted
-- text, and <C-Space> is cmp's completion trigger (see plugins/cmp.lua)
vim.keymap.set("n", "<C-i>", vim.lsp.buf.document_highlight)
vim.keymap.set("n", "<C-S-I>", vim.lsp.buf.clear_references)
vim.keymap.set("n", "<c-space>", vim.lsp.buf.code_action)
vim.keymap.set("n", "<C-a>", vim.lsp.buf.rename)

return M
