return {
	settings = {
		Lua = { -- https://luals.github.io/wiki/settings/
			completion = { autoRequire = false, showParams = false, callSnippet = 'Replace' },
			diagnostics = { globals = { 'vim' } },
			-- formatting is handled by conform (stylua), so no Lua.format block here
			hint = { enable = true, paramName = 'Disable', setType = true },
			runtime = { version = 'LuaJIT' },
			type = { castNumberToInteger = true, weakNilCheck = true, weakUnionCheck = true },
			workspace = {
				checkThirdParty = false,
				library = { os.getenv 'HOME' .. '/.config/nvim/init.lua' },
			},
		},
	},
}
