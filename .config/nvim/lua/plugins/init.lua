return {
	{
		"havrak/gruvbox",
		lazy = false,
		priority = 999,
		config = function()
			vim.g.gruvbox_italic = 1
			vim.g.gruvbox_contrast_dark = "hard"
			vim.cmd.colorscheme("gruvbox")
		end,
	},
	{ "numToStr/Comment.nvim", event = "VeryLazy", opts = {} },
	{
		"neovim/nvim-lspconfig",
		dependencies = {
			"hrsh7th/cmp-nvim-lsp",
			-- { 'j-hui/fidget.nvim', opts = {} },
		},
		event = "VeryLazy",
		config = function()
			require("mylsp")
		end,
	},
	{
		"folke/lazydev.nvim",
		dependencies = "nvim-lspconfig",
		ft = "lua",
		config = function()
			require("lazydev").setup({})
		end,
	},
	{
		"chomosuke/typst-preview.nvim",
		ft = "typst",
		version = "1.*",
		build = function()
			require("typst-preview").update()
		end,
	},
}
