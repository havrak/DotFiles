local M = {}

M.dir = vim.fn.stdpath("config") .. "/session"

local function sessions()
  local files = vim.fn.readdir(M.dir)
  local out = {}
  for _, f in ipairs(files) do
    local p = M.dir .. "/" .. f
    out[#out + 1] = { name = f, path = p, mtime = vim.fn.getftime(p) }
  end
  table.sort(out, function(a, b) return a.mtime > b.mtime end)
  return out
end

function M.save(name)
  name = name or vim.fn.input("Session name: ", "")
  if name == "" then return end
  vim.fn.mkdir(M.dir, "p")
  local path = M.dir .. "/" .. name
  vim.cmd("mksession! " .. vim.fn.fnameescape(path))
  vim.notify("Session saved: " .. name)
end

function M.load(name)
  local path = type(name) == "string" and (name:match("^/") and name or M.dir .. "/" .. name)
  if not path or vim.fn.filereadable(path) == 0 then
    return vim.notify("No such session", vim.log.levels.WARN)
  end
  if vim.fn.argc() > 0 or #vim.tbl_filter(function(b)
    return vim.bo[b].buflisted and vim.bo[b].modified
  end, vim.api.nvim_list_bufs()) > 0 then
    if vim.fn.confirm("Load session, discarding buffers?", "&Yes\n&No", 2) ~= 1 then return end
  end
  vim.cmd("silent! %bwipeout!")
  vim.cmd("source " .. vim.fn.fnameescape(path))
  vim.v.this_session = path
end

function M.delete(name)
  name = type(name) == "string" and name or ""
  if name == "" then return end
  vim.fn.delete(M.dir .. "/" .. name)
  vim.notify("Session deleted: " .. name)
end

-- picker over sessions
function M.picker()
  local items = vim.tbl_map(function(s)
    return { text = s.name }
  end, sessions())
  Snacks.picker.pick({
    title = "Sessions",
    items = items,
    format = "text",
    -- list only: no preview window in the layout tree, the session name is the whole item
    layout = {
      cycle = true,
      hidden = { "preview" },
      layout = {
        box = "vertical",
        border = true,
        title = "{title}",
        width = 0.4,
        height = 0.4,
        { win = "input", height = 1, border = "bottom" },
        { win = "list", border = "none" },
      },
    },
    win = {
      list = {
        keys = {
          ["<C-d>"] = "delete",
        },
      },
    },
    confirm = function(picker, item)
      picker:close()
      if item then M.load(item.text) end
    end,
    actions = {
      delete = function(picker, item)
        if item then M.delete(item.text); picker:close(); M.picker() end
      end,
    },
  })
end

return M
