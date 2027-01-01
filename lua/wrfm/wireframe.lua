local renderer = require("wrfm.renderer")
local float = require("wrfm.float")
local inline = require("wrfm.inline")
local validate = require("wrfm.validate")

local uv = vim.uv or vim.loop

---@class WrfmModelOptions
---@field id? string registry identity (default "wrfm-N")
---@field width? integer canvas width in braille cells (default config.default_width)
---@field height? integer canvas height in braille cells (default config.default_height)
---@field x? integer target-relative x; float offset (nil centers), inline column (default 0)
---@field y? integer target-relative y; float offset (nil centers), inline line (default 0)
---@field window? integer anchor the floating window to this window instead of the editor grid
---@field buffer? integer display inline in this buffer via virtual lines
---@field border? boolean float border (default false, seamless)
---@field spin? boolean start/continue auto-spin (default config.spin)
---@field spin_speed? number radians per tick (default config.spin_speed)
---@field pitch? number initial pitch in degrees (default config.pitch)
---@field yaw? number initial yaw in degrees (default 0)
---@field fov? number field of view in degrees (default config.fov)
---@field distance? number camera distance, nil = auto-fit (default config.distance)

---@class WrfmWireframe
---@field id string
---@field path? string source file when loaded from disk
---@field vertices WrfmVec3[]
---@field edges WrfmEdge[]
---@field req_width integer requested canvas width
---@field req_height integer requested canvas height
---@field width integer resolved canvas width
---@field height integer resolved canvas height
---@field x? integer
---@field y? integer
---@field border boolean
---@field spin boolean
---@field spin_speed number
---@field pitch number radians
---@field yaw number radians
---@field rot number[][]
---@field fov number degrees
---@field distance? number pinned camera distance
---@field fit_dist number auto-fit camera distance
---@field anchor_win? integer
---@field anchor_buf? integer
---@field inline_buf? integer
---@field inline_extmark_id? integer
---@field winid? integer
---@field bufnr? integer
---@field _target "float"|"inline"
---@field _rendered boolean
---@field timer? uv.uv_timer_t
local Wireframe = {}
Wireframe.__index = Wireframe

local KNOWN_OPTIONS = {
  id = true,
  width = true,
  height = true,
  x = true,
  y = true,
  window = true,
  buffer = true,
  border = true,
  spin = true,
  spin_speed = true,
  pitch = true,
  yaw = true,
  fov = true,
  distance = true,
}

local next_id = 0

---@return WrfmConfig
local function config()
  return require("wrfm").config
end

---@param value any?
---@param fallback any
---@return any
local function opt(value, fallback)
  if value ~= nil then
    return value
  end
  return fallback
end

---Build a wireframe from parsed geometry.
---@param vertices WrfmVec3[]
---@param edges WrfmEdge[]
---@param options WrfmModelOptions?
---@return WrfmWireframe
function Wireframe.new(vertices, edges, options)
  options = options or {}
  if type(options) ~= "table" then
    error(("wrfm: options must be a table, got %s"):format(type(options)), 0)
  end
  for key in pairs(options) do
    if not KNOWN_OPTIONS[key] then
      error(("wrfm: unknown option '%s'"):format(key), 0)
    end
  end

  local cfg = config()
  local inline_buf = options.buffer
  if inline_buf ~= nil and options.window ~= nil then
    error("wrfm: pass either window or buffer, not both", 0)
  end
  local anchor_win, anchor_buf
  if inline_buf ~= nil then
    if type(inline_buf) ~= "number" or not vim.api.nvim_buf_is_valid(inline_buf) then
      error("wrfm: buffer is not valid", 0)
    end
  else
    anchor_win = options.window
    if anchor_win ~= nil then
      if type(anchor_win) ~= "number" or not vim.api.nvim_win_is_valid(anchor_win) then
        error("wrfm: window is not valid", 0)
      end
      anchor_buf = vim.api.nvim_win_get_buf(anchor_win)
    end
  end

  local req_width = validate.positive_integer(opt(options.width, cfg.default_width), "width")
  local req_height = validate.positive_integer(opt(options.height, cfg.default_height), "height")
  local x, y
  if options.x ~= nil then
    x = validate.integer(options.x, "x")
  end
  if options.y ~= nil then
    y = validate.integer(options.y, "y")
  end
  local is_inline = inline_buf ~= nil
  if is_inline then
    x = x or 0
    y = y or 0
    if x < 0 or y < 0 then
      error("wrfm: x and y must be non-negative for buffer targets", 0)
    end
  end

  local border = false
  if options.border ~= nil then
    border = validate.boolean(options.border, "border")
  end
  local spin = validate.boolean(opt(options.spin, cfg.spin), "spin")
  local spin_speed = validate.finite_number(opt(options.spin_speed, cfg.spin_speed), "spin_speed")
  local pitch_deg = validate.finite_number(opt(options.pitch, cfg.pitch), "pitch")
  local yaw_deg = validate.finite_number(opt(options.yaw, 0), "yaw")
  local fov = validate.fov(opt(options.fov, cfg.fov))
  local distance = opt(options.distance, cfg.distance)
  if distance ~= nil then
    validate.finite_number(distance, "distance")
    if distance <= 0 then
      error(("wrfm: distance must be positive, got %s"):format(vim.inspect(distance)), 0)
    end
  end
  local id = options.id
  if id ~= nil then
    if type(id) ~= "string" then
      error(("wrfm: id must be a string, got %s"):format(type(id)), 0)
    end
    if id == "" then
      error("wrfm: id must not be empty", 0)
    end
  else
    next_id = next_id + 1
    id = "wrfm-" .. next_id
  end

  local pitch = math.rad(pitch_deg)
  local yaw = math.rad(yaw_deg)
  return setmetatable({
    id = id,
    vertices = vertices,
    edges = edges,
    req_width = req_width,
    req_height = req_height,
    width = req_width,
    height = req_height,
    x = x,
    y = y,
    border = border,
    spin = spin,
    spin_speed = spin_speed,
    pitch = pitch,
    yaw = yaw,
    rot = renderer.rotation(pitch, yaw),
    fov = fov,
    distance = distance,
    fit_dist = renderer.fit_distance(vertices, fov),
    anchor_win = anchor_win,
    anchor_buf = anchor_buf,
    inline_buf = inline_buf,
    inline_extmark_id = nil,
    winid = nil,
    bufnr = nil,
    _target = is_inline and "inline" or "float",
    _rendered = false,
    timer = nil,
  }, Wireframe)
end

---@private
---@param width integer
---@param height integer
---@return WrfmView
function Wireframe:_view(width, height)
  return {
    rot = self.rot,
    pitch = self.pitch,
    yaw = self.yaw,
    dist = self.distance or self.fit_dist,
    width = width,
    height = height,
    fov_deg = self.fov,
  }
end

---@private
function Wireframe:_stop_timer()
  if self.timer then
    local timer = self.timer
    self.timer = nil
    timer:stop()
    timer:close()
  end
end

---@private
function Wireframe:_start_timer()
  self:_stop_timer()
  local interval = math.max(1, math.floor(1000 / math.max(config().fps, 1)))
  local timer = uv.new_timer()
  self.timer = timer
  timer:start(0, interval, function()
    vim.schedule(function()
      if self.timer ~= timer then
        return
      end
      self:_tick()
    end)
  end)
end

---@private
---@return boolean
function Wireframe:_alive()
  if self._target == "inline" then
    return inline.is_alive(self)
  end
  return float.is_alive(self)
end

---Whether the target is currently displayed in the active tab. Spin skips
---frames for hidden targets so background tabs cost nothing.
---@private
---@return boolean
function Wireframe:_visible()
  if self._target == "inline" then
    return vim.fn.bufwinid(self.inline_buf) ~= -1
  end
  if not (self.winid and vim.api.nvim_win_is_valid(self.winid)) then
    return false
  end
  local ok, tab = pcall(vim.api.nvim_win_get_tabpage, self.winid)
  return ok and tab == vim.api.nvim_get_current_tabpage()
end

---@private
function Wireframe:_tick()
  if not self._rendered or not self.timer then
    return
  end
  if not self:_alive() then
    self:clear()
    return
  end
  if not self:_visible() then
    return
  end
  self.rot = renderer.mat_mul(self.rot, renderer.rot_y(self.spin_speed))
  self.yaw = renderer.normalize_angle(self.yaw + self.spin_speed)
  self:_repaint()
end

---@private
---@return boolean
function Wireframe:_repaint()
  local lines = renderer.render_frame(self, self:_view(self.width, self.height))
  if self._target == "inline" then
    return inline.paint(self, lines)
  end
  return float.paint(self, lines)
end

---@private
---@param geometry table
function Wireframe:_apply_geometry(geometry)
  if type(geometry) ~= "table" then
    error(("wrfm: render geometry must be a table, got %s"):format(type(geometry)), 0)
  end
  for key in pairs(geometry) do
    if key ~= "width" and key ~= "height" and key ~= "x" and key ~= "y" then
      error(("wrfm: unknown geometry field '%s'"):format(key), 0)
    end
  end
  if geometry.width ~= nil then
    self.req_width = validate.positive_integer(geometry.width, "width")
    if self._target == "inline" then
      self.width = self.req_width
    end
  end
  if geometry.height ~= nil then
    self.req_height = validate.positive_integer(geometry.height, "height")
    if self._target == "inline" then
      self.height = self.req_height
    end
  end
  if geometry.x ~= nil then
    local x = validate.integer(geometry.x, "x")
    if self._target == "inline" and x < 0 then
      error(("wrfm: x must be non-negative for buffer targets, got %s"):format(vim.inspect(x)), 0)
    end
    self.x = x
  end
  if geometry.y ~= nil then
    local y = validate.integer(geometry.y, "y")
    if self._target == "inline" and y < 0 then
      error(("wrfm: y must be non-negative for buffer targets, got %s"):format(vim.inspect(y)), 0)
    end
    self.y = y
  end
end

---Display the wireframe and start its spin timer when spin is enabled.
---Optional geometry updates width/height and target-relative x/y first.
---@param geometry? { width?: integer, height?: integer, x?: integer, y?: integer }
function Wireframe:render(geometry)
  if geometry ~= nil then
    self:_apply_geometry(geometry)
  end
  if self._target == "inline" then
    inline.validate(self)
  else
    float.validate(self)
    if not float.sync(self) then
      error("wrfm: window is not valid", 0)
    end
  end
  self:_repaint()
  self._rendered = true
  if self.spin then
    self:_start_timer()
  else
    self:_stop_timer()
  end
end

---Remove the displayed wireframe and stop its timer. The object stays
---registered and can be rendered again.
function Wireframe:clear()
  self:_stop_timer()
  if self._target == "inline" then
    inline.clear(self)
  else
    float.close(self)
  end
  self._rendered = false
end

---Move the display to target-relative coordinates: float x/y are offsets from
---the anchor's top-left corner, inline x/y are visual column and buffer line.
---@param x integer
---@param y integer
function Wireframe:move(x, y)
  validate.integer(x, "x")
  validate.integer(y, "y")
  if self._target == "inline" and (x < 0 or y < 0) then
    error("wrfm: x and y must be non-negative for buffer targets", 0)
  end
  self.x = x
  self.y = y
  if not self._rendered then
    return
  end
  if not self:_alive() then
    self:clear()
    return
  end
  if self._target == "inline" then
    inline.validate(self)
  else
    float.sync(self)
  end
  self:_repaint()
end

---Toggle or set auto-spin. Starts the timer immediately when rendered.
---@param enabled? boolean nil toggles the current state
function Wireframe:set_spin(enabled)
  if enabled == nil then
    enabled = not self.spin
  else
    validate.boolean(enabled, "spin")
  end
  self.spin = enabled
  if not self._rendered then
    return
  end
  if enabled then
    self:_start_timer()
  else
    self:_stop_timer()
  end
end

---Render the current view state as text lines without displaying them.
---Optional width/height override the canvas for this call only.
---@param geometry? { width?: integer, height?: integer }
---@return string[] lines
function Wireframe:frame(geometry)
  local width, height = self.req_width, self.req_height
  if geometry ~= nil then
    if type(geometry) ~= "table" then
      error(("wrfm: frame geometry must be a table, got %s"):format(type(geometry)), 0)
    end
    for key in pairs(geometry) do
      if key ~= "width" and key ~= "height" then
        error(("wrfm: unknown frame field '%s'"):format(key), 0)
      end
    end
    if geometry.width ~= nil then
      width = validate.positive_integer(geometry.width, "width")
    end
    if geometry.height ~= nil then
      height = validate.positive_integer(geometry.height, "height")
    end
  end
  return renderer.render_frame(self, self:_view(width, height))
end

---Recompute the float layout after a resize and repaint. No-op for inline
---targets.
---@private
function Wireframe:_relayout()
  if not self._rendered or self._target ~= "float" then
    return
  end
  if not self:_alive() then
    self:clear()
    return
  end
  float.sync(self)
  self:_repaint()
end

return Wireframe
