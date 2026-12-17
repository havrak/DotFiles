vim.api.nvim_create_user_command("SSave", function()
  require("session").save()
end, { desc = "Save current session", force = true })

vim.api.nvim_create_user_command("SLoad", function()
  require("session").picker()
end, { desc = "Load session", force = true })
