local M = {}

local function fail(name, expected, value)
  error(("wrfm: %s must be %s, got %s"):format(name, expected, vim.inspect(value)), 0)
end

---@param value any
---@param name string
---@return number
function M.positive_integer(value, name)
  if type(value) ~= "number" or value < 1 or value % 1 ~= 0 then
    fail(name, "a positive integer", value)
  end
  return value
end

---@param value any
---@param name string
---@return number
function M.integer(value, name)
  if type(value) ~= "number" or value % 1 ~= 0 then
    fail(name, "an integer", value)
  end
  return value
end

---@param value any
---@param name string
---@return number
function M.finite_number(value, name)
  if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
    fail(name, "a finite number", value)
  end
  return value
end

---@param value any
---@param name string
---@return boolean
function M.boolean(value, name)
  if type(value) ~= "boolean" then
    fail(name, "a boolean", value)
  end
  return value
end

---@param value any
---@return number
function M.fov(value)
  if type(value) ~= "number" or not (value >= 0.1 and value <= 179.9) then
    error(("wrfm: fov must be a number from 0.1 to 179.9, got %s"):format(vim.inspect(value)), 0)
  end
  return value
end

return M
