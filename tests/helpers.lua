-- Shared test utilities for wrfm.nvim specs.
local M = {}

function M.repo_dir()
  local here = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h")
  return vim.fs.dirname(here)
end

function M.fixture_model(name)
  return M.repo_dir() .. "/tests/fixtures/models/" .. name .. ".wrfm"
end

function M.read_file(path)
  local handle = io.open(path, "r")
  if not handle then
    return nil
  end
  local text = handle:read("*a")
  handle:close()
  return text
end

function M.braille_cells(bufnr)
  local count = 0
  for _, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
    if line ~= "" then
      count = count + vim.fn.strchars(line)
    end
  end
  return count
end

---Create a scratch buffer, optionally fill it, and show it in the current
---window so inline previews are considered visible.
---@param lines? string[]
---@return integer bufnr
function M.show_buffer(lines)
  local buf = vim.api.nvim_create_buf(false, true)
  if lines then
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  end
  vim.api.nvim_win_set_buf(0, buf)
  return buf
end

---Raw extmarks owned by the inline display target.
---@param bufnr integer
---@return any[]
function M.inline_extmarks(bufnr)
  local ns_id = vim.api.nvim_get_namespaces()["wrfm-inline"]
  if not ns_id then
    return {}
  end
  return vim.api.nvim_buf_get_extmarks(bufnr, ns_id, 0, -1, { details = true })
end

---Text lines held in the first inline extmark's virtual lines, plus details
---and the raw mark tuple `{ id, row, col, details }`.
---@param bufnr integer
---@return string[]? lines
---@return table? details
---@return any[]? mark
function M.virt_lines(bufnr)
  local marks = M.inline_extmarks(bufnr)
  if #marks == 0 then
    return nil, nil, nil
  end
  local details = marks[1][4]
  local lines = {}
  for i, chunk in ipairs(details.virt_lines or {}) do
    local text = {}
    for _, part in ipairs(chunk) do
      text[#text + 1] = part[1]
    end
    lines[i] = table.concat(text)
  end
  return lines, details, marks[1]
end

local _saved_env = {}

function M.prepare(opts)
  opts = opts or {}
  _saved_env.columns = vim.o.columns
  _saved_env.lines = vim.o.lines
  _saved_env.cmdheight = vim.o.cmdheight
  vim.o.columns = opts.columns or 120
  vim.o.lines = opts.lines or 40
  vim.o.cmdheight = 1
  local wrfm = require("wrfm")
  wrfm.clear()
  local cfg = wrfm.config
  cfg.highlight = "Yellow"
  cfg.fps = 60
  cfg.spin = true
  cfg.spin_speed = 0.02
  cfg.pitch = 23
  cfg.fov = 60
  cfg.distance = nil
  cfg.default_width = 60
  cfg.default_height = 24
end

function M.restore_env()
  if _saved_env.columns then
    vim.o.columns = _saved_env.columns
  end
  if _saved_env.lines then
    vim.o.lines = _saved_env.lines
  end
  if _saved_env.cmdheight then
    vim.o.cmdheight = _saved_env.cmdheight
  end
end

---Build a `.wrfm` document from `{ vertices = ..., edges = ... }`.
---@param spec { vertices: number[][], edges: number[][] }
---@return string
function M.fixture(spec)
  local vertices = spec.vertices
  local edges = spec.edges
  local lines = { "wrfm 1", ("vertices %d edges %d"):format(#vertices, #edges), "" }
  for _, point in ipairs(vertices) do
    lines[#lines + 1] = ("v %g %g %g"):format(point[1], point[2], point[3])
  end
  lines[#lines + 1] = ""
  for _, edge in ipairs(edges) do
    lines[#lines + 1] = ("e %d %d"):format(edge[1], edge[2])
  end
  lines[#lines + 1] = ""
  return table.concat(lines, "\n")
end

function M.fixture_cube()
  return {
    vertices = {
      { -1, -1, -1 },
      { 1, -1, -1 },
      { 1, 1, -1 },
      { -1, 1, -1 },
      { -1, -1, 1 },
      { 1, -1, 1 },
      { 1, 1, 1 },
      { -1, 1, 1 },
    },
    edges = {
      { 0, 1 },
      { 1, 2 },
      { 2, 3 },
      { 3, 0 },
      { 4, 5 },
      { 5, 6 },
      { 6, 7 },
      { 7, 4 },
      { 0, 4 },
      { 1, 5 },
      { 2, 6 },
      { 3, 7 },
    },
  }
end

return M
