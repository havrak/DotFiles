--- Clear LaTeX build files for a .tex file.
--- Replaces the `texclear` shell script.
local M = {}

local cleanup_suffixes = {
  '4tc',
  'xref',
  'tmp',
  'pyc',
  'pyo',
  'fls',
  'vrb',
  'fdb_latexmk',
  'bak',
  'xmpdata',
  'swp',
  'aux',
  'log',
  'synctex(busy)',
  'lof',
  'lot',
  'maf',
  'idx',
  'mtc',
  'mtc0',
  'nav',
  'out',
  'snm',
  'toc',
  'bcf',
  'run.xml',
  'synctex.gz',
  'blg',
  'bbl',
  'xmp',
  'xmpi',
}

local function has_cleanup_suffix(name)
  for _, suffix in ipairs(cleanup_suffixes) do
    local tail = '.' .. suffix
    if #name >= #tail and name:sub(-#tail) == tail then
      return true
    end
  end
  return false
end

--- Clear build files for {path} (default: current buffer).
function M.clear(path)
  path = path or vim.api.nvim_buf_get_name(0)
  if not path or not path:match('%.tex$') then
    return
  end

  local file = vim.uv.fs_realpath(path) or vim.fn.fnamemodify(path, ':p')
  local dir = vim.fs.dirname(file)
  if vim.fn.isdirectory(dir) == 0 then
    return
  end

  for name, kind in vim.fs.dir(dir) do
    local fullpath = dir .. '/' .. name
    if kind == 'directory' then
      if name:match('^_minted') then
        -- `find -type d -delete` only removes empty directories.
        vim.uv.fs_rmdir(fullpath)
      end
    elseif kind == 'file' and has_cleanup_suffix(name) then
      vim.fn.delete(fullpath)
    end
  end
end

return M
