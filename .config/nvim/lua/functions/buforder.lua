-- Tab-bar order for listed buffers.
--
-- lualine's `buffers` component is this config's tabline and it walks listed
-- buffers in buffer-number order; Neovim numbers buffers on creation and has
-- no API to renumber them.  So the display order is kept here instead: known
-- buffers keep their relative order, newly listed buffers join at the end,
-- and closed buffers drop out on the next read.
--
-- Everything that numbers or walks the tab bar (the lualine component, the
-- F-key jumps, gt/gT, Ctrl+PageUp/Down) reads this same list.

local M = {}

-- bufnrs in display order; may contain stale or missing entries
local order = {}

local function listed()
	local out = {}
	for _, b in ipairs(vim.api.nvim_list_bufs()) do
		if vim.bo[b].buflisted and vim.bo[b].buftype ~= "quickfix" then
			out[#out + 1] = b
		end
	end
	return out
end

local function index_of(list, buf)
	for i, b in ipairs(list) do
		if b == buf then
			return i
		end
	end
end

--- Current tab-bar order of the listed buffers.
---@return integer[] bufnrs, left to right
function M.list()
	local live = listed()
	local is_live, seen = {}, {}
	local out = {}
	for _, b in ipairs(live) do
		is_live[b] = true
	end
	for _, b in ipairs(order) do
		if is_live[b] and not seen[b] then
			seen[b] = true
			out[#out + 1] = b
		end
	end
	for _, b in ipairs(live) do
		if not seen[b] then
			out[#out + 1] = b
		end
	end
	order = out
	return out
end

--- The buffer `delta` places after `buf` in the order, wrapping around.
---@param buf integer|nil defaults to the current buffer
---@param delta integer
---@return integer|nil target bufnr
function M.step(buf, delta)
	local list = M.list()
	local i = index_of(list, buf or vim.api.nvim_get_current_buf())
	if not i or #list == 0 then
		return nil
	end
	return list[(i - 1 + delta) % #list + 1]
end

--- Move `buf` `delta` places in the order; clamped at the ends.
---@param buf integer|nil defaults to the current buffer
---@param delta integer
---@return boolean moved
function M.move(buf, delta)
	local list = M.list()
	local i = index_of(list, buf or vim.api.nvim_get_current_buf())
	if not i then
		return false
	end
	local j = i + delta
	if j < 1 or j > #list then
		return false
	end
	list[i], list[j] = list[j], list[i]
	order = list
	return true
end

--- Make lualine redraw the tabline after the order changed.
local function refresh()
	local ok, lualine = pcall(require, "lualine")
	if ok then
		lualine.refresh({ scope = "tabpage", place = { "tabline" } })
	else
		vim.cmd("redrawtabline")
	end
end

--- Go to the buffer `delta` places from the current one (wraps around).
---@param delta integer
function M.jump(delta)
	local target = M.step(nil, delta)
	if target then
		vim.api.nvim_set_current_buf(target)
	end
end

--- Move the current buffer `delta` places and redraw the tab bar.
---@param delta integer
function M.move_current(delta)
	if M.move(nil, delta) then
		refresh()
	end
end

return M
