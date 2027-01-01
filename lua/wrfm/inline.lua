-- Buffer-inline display target.
--
-- The wireframe is attached to a buffer position as virtual lines, so it
-- occupies its own screen rows (works on empty lines and empty buffers),
-- scrolls with the buffer, and never modifies the buffer's real text. x is a
-- visual column offset (leading spaces), y is the buffer line the block is
-- inserted before; y == line_count appends after the last line.

local api = vim.api
local NS = api.nvim_create_namespace("wrfm-inline")

local M = {}

---@param view WrfmWireframe
---@return integer row
---@return boolean above
local function anchor(view)
  local count = api.nvim_buf_line_count(view.inline_buf)
  if view.y < count then
    return view.y, true
  end
  return count - 1, false
end

---Validate the inline target for an explicit render call.
---@param view WrfmWireframe
function M.validate(view)
  if not (view.inline_buf and api.nvim_buf_is_valid(view.inline_buf)) then
    error("wrfm: buffer is not valid", 0)
  end
  local count = api.nvim_buf_line_count(view.inline_buf)
  if view.y < 0 or view.y > count then
    error(("wrfm: line %d is out of range (buffer has %d lines)"):format(view.y, count), 0)
  end
end

---@param view WrfmWireframe
---@return boolean
function M.is_alive(view)
  if not (view.inline_buf and api.nvim_buf_is_valid(view.inline_buf)) then
    return false
  end
  return view.y >= 0 and view.y <= api.nvim_buf_line_count(view.inline_buf)
end

---Paint one frame as virtual lines anchored at the configured buffer line.
---@param view WrfmWireframe
---@param lines string[]
---@return boolean
function M.paint(view, lines)
  local buf = view.inline_buf
  local row, above = anchor(view)
  local prefix = view.x > 0 and string.rep(" ", view.x) or ""
  local chunks = {}
  for i, line in ipairs(lines) do
    if prefix == "" then
      chunks[i] = { { line, "WrfmPreview" } }
    else
      chunks[i] = { { prefix, "Normal" }, { line, "WrfmPreview" } }
    end
  end
  local opts = { virt_lines = chunks, virt_lines_above = above }
  if view.inline_extmark_id ~= nil then
    opts.id = view.inline_extmark_id
  end
  local ok, id = pcall(api.nvim_buf_set_extmark, buf, NS, row, 0, opts)
  if ok then
    view.inline_extmark_id = id
    return true
  end
  return false
end

---Delete the wireframe's virtual lines.
---@param view WrfmWireframe
function M.clear(view)
  if view.inline_extmark_id ~= nil then
    if view.inline_buf and api.nvim_buf_is_valid(view.inline_buf) then
      pcall(api.nvim_buf_del_extmark, view.inline_buf, NS, view.inline_extmark_id)
    end
    view.inline_extmark_id = nil
  end
end

return M
