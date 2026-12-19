local venv_path = (os.getenv 'HOME' or '') .. '/.pyenv/versions/'

return {
	on_attach = function(client)
		-- root_markers guarantees a .python-version above the buffer, but not
		-- necessarily in root_dir itself, so search upwards
		local fname = vim.fs.find('.python-version', {
			path = vim.fn.expand('%:p:h'),
			upward = true,
			type = 'file',
		})[1]
		if not fname then
			return
		end

		local ok, env = pcall(vim.fn.readfile, fname)
		env = ok and type(env) == 'table' and vim.trim(env[1] or '') or ''
		if env == '' then
			return
		end

		local python = {
			pythonPath = venv_path .. env .. '/bin/python',
			venv = env,
		}
		local settings = (client.settings or client.config.settings) or {}
		settings.python = vim.tbl_deep_extend('force', settings.python or {}, python)
	end,
	root_markers = { '.python-version' },
	settings = {
		pyright = {
			autoImportCompletion = true,
		},
		python = {
			analysis = {
				autoSearchPaths = true,
				diagnosticMode = 'openFilesOnly',
				useLibraryCodeForTypes = true,
				typeCheckingMode = 'basic',
			},
			venvPath = venv_path,
		},
	},
}
