-- Floating-window display target.
--
-- A wireframe with a float target owns a scratch buffer and a non-focusable
-- floating window. The window is positioned relative to the editor grid, or
-- to an anchor window when one was given, and clears when that context
-- disappears. Geometry x/y are offsets from the anchor's top-left corner;
-- leaving an axis nil centers the canvas on that axis.

local api = vim.api
local NS = api.nvim_create_namespace("wrfm-float")

local M = {}

---@param view WrfmWireframe
---@return integer? width
---@return integer? height
local function anchor_bounds(view)
  if view.anchor_win then
    if not api.nvim_win_is_valid(view.anchor_win) then
      return nil
    end
    return api.nvim_win_get_width(view.anchor_win), api.nvim_win_get_height(view.anchor_win)
  end
  return vim.o.columns, math.max(vim.o.lines - vim.o.cmdheight, 1)
end

---Resolve the canvas size (clamped to the anchor) and window placement.
---@param view WrfmWireframe
---@return vim.api.keyset.win_config?
local function layout(view)
  local bounds_w, bounds_h = anchor_bounds(view)
  if not bounds_w then
    return nil
  end
  local inset = view.border and 2 or 0
  local max_w = math.max(bounds_w - inset, 1)
  local max_h = math.max(bounds_h - inset, 1)
  local width = math.min(view.req_width, max_w)
  local height = math.min(view.req_height, max_h)
  local span_col = math.max(bounds_w - width - inset, 0)
  local span_row = math.max(bounds_h - height - inset, 0)
  local col
  if view.x ~= nil then
    col = math.min(math.max(view.x, 0), span_col)
  else
    col = math.floor(span_col / 2)
  end
  local row
  if view.y ~= nil then
    row = math.min(math.max(view.y, 0), span_row)
  else
    row = math.floor(span_row / 2)
  end
  view.width = width
  view.height = height
  local config = {
    relative = view.anchor_win and "win" or "editor",
    row = row,
    col = col,
    width = width,
    height = height,
  }
  if view.anchor_win then
    config.win = view.anchor_win
  end
  return config
end

---Validate the anchor for an explicit render call and bind to its current
---buffer. A changed anchor buffer is accepted here because the caller asked to
---display again; passive changes are cleared by `is_alive`.
---@param view WrfmWireframe
function M.validate(view)
  if view.anchor_win ~= nil then
    if not api.nvim_win_is_valid(view.anchor_win) then
      error("wrfm: window is not valid", 0)
    end
    view.anchor_buf = api.nvim_win_get_buf(view.anchor_win)
  end
end

---@param view WrfmWireframe
---@return boolean
function M.is_alive(view)
  if not (view.bufnr and api.nvim_buf_is_valid(view.bufnr)) then
    return false
  end
  if not (view.winid and api.nvim_win_is_valid(view.winid)) then
    return false
  end
  if api.nvim_win_get_buf(view.winid) ~= view.bufnr then
    return false
  end
  if view.anchor_win then
    if not api.nvim_win_is_valid(view.anchor_win) then
      return false
    end
    if view.anchor_buf and api.nvim_win_get_buf(view.anchor_win) ~= view.anchor_buf then
      return false
    end
  end
  return true
end

---@param view WrfmWireframe
local function ensure_buffer(view)
  if view.bufnr and api.nvim_buf_is_valid(view.bufnr) then
    return
  end
  local buf = api.nvim_create_buf(false, true)
  api.nvim_set_option_value("buftype", "nofile", { buf = buf })
  api.nvim_set_option_value("bufhidden", "wipe", { buf = buf })
  api.nvim_set_option_value("swapfile", false, { buf = buf })
  api.nvim_set_option_value("modifiable", true, { buf = buf })
  pcall(api.nvim_buf_set_name, buf, "wrfm://" .. tostring(view.id))
  view.bufnr = buf
end

---Create or update the scratch buffer and floating window for the current
---geometry. Returns false when the anchor window is no longer valid.
---@param view WrfmWireframe
---@return boolean
function M.sync(view)
  local config = layout(view)
  if not config then
    return false
  end
  ensure_buffer(view)
  if
    view.winid
    and api.nvim_win_is_valid(view.winid)
    and api.nvim_win_get_buf(view.winid) == view.bufnr
  then
    api.nvim_win_set_config(view.winid, config)
    return true
  end
  if view.winid and api.nvim_win_is_valid(view.winid) then
    pcall(api.nvim_win_close, view.winid, true)
  end
  view.winid = nil
  local open_config = {
    relative = config.relative,
    win = config.win,
    row = config.row,
    col = config.col,
    width = config.width,
    height = config.height,
    style = "minimal",
    focusable = false,
    noautocmd = true,
    border = view.border and "rounded" or "none",
  }
  view.winid = api.nvim_open_win(view.bufnr, false, open_config)
  if not view.border then
    api.nvim_set_option_value(
      "winhighlight",
      "NormalFloat:Normal,FloatBorder:Normal",
      { win = view.winid }
    )
  end
  return true
end

---Paint one frame into the scratch buffer.
---@param view WrfmWireframe
---@param lines string[]
---@return boolean
function M.paint(view, lines)
  local buf = view.bufnr
  if not (buf and api.nvim_buf_is_valid(buf)) then
    return false
  end
  api.nvim_set_option_value("modifiable", true, { buf = buf })
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  api.nvim_buf_clear_namespace(buf, NS, 0, -1)
  for i = 0, #lines - 1 do
    api.nvim_buf_add_highlight(buf, NS, "WrfmPreview", i, 0, -1)
  end
  api.nvim_set_option_value("modifiable", false, { buf = buf })
  return true
end

---Close the float window and delete its scratch buffer.
---@param view WrfmWireframe
function M.close(view)
  if view.winid and api.nvim_win_is_valid(view.winid) then
    pcall(api.nvim_win_close, view.winid, true)
  end
  view.winid = nil
  if view.bufnr and api.nvim_buf_is_valid(view.bufnr) then
    pcall(api.nvim_buf_delete, view.bufnr, { force = true })
  end
  view.bufnr = nil
end

return M
