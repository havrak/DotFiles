--- Open a document in the appropriate viewer/previewer.
--- Replaces the `opout` shell script.
local M = {}

--- Open {path} (default: current buffer) using its configured viewer.
function M.open(path)
  -- if vim.bo.filetype == 'typst' then
  --   vim.cmd('TypstPreview')
  --   return
  -- end

  path = path or vim.api.nvim_buf_get_name(0)
  if path == '' then
    return
  end

  local stem, ext = path:match('^(.*)%.([^./]+)$')
  if not stem then
    return
  end

  local viewer, target
  if ext == 'html' then
    viewer, target = vim.env.BROWSER or 'firefox', path
  elseif ext == 'tex' then
    viewer = vim.env.READER or 'evince'
    -- paged TeX sources ("X P12.tex") all compile to "X P00.pdf", see `compiler`
    target = (stem:gsub('%sP%d*$', ' P00')) .. '.pdf'
  elseif vim.tbl_contains({ 'md', 'rmd', 'ms', 'me', 'mom', 'typ' }, ext) then
    viewer, target = vim.env.READER or 'zathura', stem .. '.pdf'
  else
    return
  end

  if vim.fn.executable(viewer) == 0 then
    return vim.notify(('opout: %s not found'):format(viewer), vim.log.levels.ERROR)
  end

  -- detached: survives nvim exiting. Output is discarded instead of printed over
  -- the TUI (`stdout = false` would inherit the terminal, not redirect it).
  vim.system({ viewer, target }, {
    detach = true,
    stdout = function() end,
    stderr = function() end,
  })
end

return M
