local Wireframe = require("wrfm.wireframe")
local parser = require("wrfm.parser")
local highlight = require("wrfm.highlight")
local validate = require("wrfm.validate")

---@class WrfmConfig
---@field highlight string wireframe color: hex "#RRGGBB" or a theme highlight group to link
---@field fps number animation frame rate
---@field spin boolean default auto-spin for new wireframes
---@field spin_speed number default radians per spin tick
---@field pitch number default initial pitch in degrees
---@field fov number default field of view in degrees (0.1-179.9)
---@field distance? number default camera distance, nil = auto-fit
---@field default_width integer default canvas width in braille cells
---@field default_height integer default canvas height in braille cells

local M = {}

---@type WrfmConfig
M.config = {
  highlight = "Yellow",
  fps = 60,
  spin = true,
  spin_speed = 0.02,
  pitch = 23,
  fov = 60,
  distance = nil,
  default_width = 60,
  default_height = 24,
}

local KNOWN_CONFIG = {
  highlight = true,
  fps = true,
  spin = true,
  spin_speed = true,
  pitch = true,
  fov = true,
  distance = true,
  default_width = true,
  default_height = true,
}

-- True once the user explicitly configured `highlight`. Explicit values force
-- the WrfmPreview definition; the unset default stays a theme-friendly link.
local highlight_explicit = false

---@param options table
local function validate_config(options)
  if options.highlight ~= nil then
    highlight.resolve(options.highlight)
  end
  if options.fps ~= nil then
    validate.finite_number(options.fps, "fps")
    if options.fps <= 0 then
      error(("wrfm: fps must be positive, got %s"):format(vim.inspect(options.fps)), 0)
    end
  end
  if options.spin ~= nil then
    validate.boolean(options.spin, "spin")
  end
  if options.spin_speed ~= nil then
    validate.finite_number(options.spin_speed, "spin_speed")
  end
  if options.pitch ~= nil then
    validate.finite_number(options.pitch, "pitch")
  end
  if options.fov ~= nil then
    validate.fov(options.fov)
  end
  if options.distance ~= nil then
    validate.finite_number(options.distance, "distance")
    if options.distance <= 0 then
      error(("wrfm: distance must be positive, got %s"):format(vim.inspect(options.distance)), 0)
    end
  end
  if options.default_width ~= nil then
    validate.positive_integer(options.default_width, "default_width")
  end
  if options.default_height ~= nil then
    validate.positive_integer(options.default_height, "default_height")
  end
end

---Merge configuration options. Validates before mutating; unknown keys raise.
---@param options? WrfmConfig
function M.setup(options)
  options = options or {}
  if type(options) ~= "table" then
    error(("wrfm.setup: options must be a table, got %s"):format(type(options)), 0)
  end
  for key in pairs(options) do
    if not KNOWN_CONFIG[key] then
      error(("wrfm.setup: unknown option '%s'"):format(key), 0)
    end
  end
  validate_config(options)
  for key, value in pairs(options) do
    M.config[key] = value
  end
  if options.highlight ~= nil then
    highlight_explicit = true
  end
  M._apply_highlight()
end

---@private
function M._apply_highlight()
  highlight.apply(M.config.highlight, { force = highlight_explicit })
end

local wireframes = {}
local hooks_installed = false

---@private
function M._sweep()
  for _, wireframe in ipairs({ unpack(wireframes) }) do
    if wireframe._rendered and not wireframe:_alive() then
      wireframe:clear()
    end
  end
end

---@private
function M._relayout_all()
  for _, wireframe in ipairs({ unpack(wireframes) }) do
    if wireframe._rendered and wireframe._target == "float" then
      wireframe:_relayout()
    end
  end
end

---@private
function M._ensure_hooks()
  if hooks_installed then
    return
  end
  hooks_installed = true
  local group = vim.api.nvim_create_augroup("wrfm", { clear = true })
  vim.api.nvim_create_autocmd({ "WinClosed", "TabEnter", "BufEnter" }, {
    group = group,
    callback = function()
      vim.schedule(function()
        M._sweep()
      end)
    end,
  })
  vim.api.nvim_create_autocmd("VimResized", {
    group = group,
    callback = vim.schedule_wrap(function()
      M._relayout_all()
    end),
  })
  vim.api.nvim_create_autocmd("WinResized", {
    group = group,
    callback = vim.schedule_wrap(function(event)
      local resized = (event.data and event.data.windows) or vim.v.event.windows or {}
      for _, wireframe in ipairs({ unpack(wireframes) }) do
        if
          wireframe._rendered
          and wireframe._target == "float"
          and wireframe.anchor_win
          and vim.tbl_contains(resized, wireframe.anchor_win)
        then
          wireframe:_relayout()
        end
      end
    end),
  })
end

---@param text string
---@param path string?
---@param options WrfmModelOptions?
---@return WrfmWireframe
local function create(text, path, options)
  local data = parser.parse(text)
  local wireframe = Wireframe.new(data.vertices, data.edges, options)
  wireframe.path = path
  wireframes[#wireframes + 1] = wireframe
  M._ensure_hooks()
  return wireframe
end

---Load a `.wrfm` model into a new wireframe object.
---@param path string
---@param options? WrfmModelOptions
---@return WrfmWireframe
function M.from_file(path, options)
  local handle, err = io.open(path, "r")
  if not handle then
    error(("wrfm: cannot read '%s': %s"):format(path, err or "?"), 0)
  end
  local text = handle:read("*a")
  handle:close()
  return create(text, path, options)
end

---Build a wireframe object from `.wrfm` text without reading a file.
---@param text string
---@param options? WrfmModelOptions
---@return WrfmWireframe
function M.from_string(text, options)
  if type(text) ~= "string" then
    error(("wrfm: from_string expects model text, got %s"):format(type(text)), 0)
  end
  return create(text, nil, options)
end

---All registered wireframe objects, in creation order.
---@return WrfmWireframe[]
function M.get_wireframes()
  return { unpack(wireframes) }
end

---Clear and unregister wireframes: all of them, or every object whose id
---matches.
---@param id? string
function M.clear(id)
  for index = #wireframes, 1, -1 do
    local wireframe = wireframes[index]
    if id == nil or wireframe.id == id then
      wireframe:clear()
      table.remove(wireframes, index)
    end
  end
end

M._apply_highlight()

return M
