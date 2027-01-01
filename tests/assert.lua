local M = {}

---@param message string
local function fail(message)
  error(message, 3)
end

---@param value any
---@return string
local function inspect(value)
  return vim.inspect(value)
end

M.are = {}

---@param expected any
---@param actual any
---@param message string?
function M.are.same(expected, actual, message)
  if not vim.deep_equal(expected, actual) then
    fail(
      (message or "values differ")
        .. "\nexpected: "
        .. inspect(expected)
        .. "\nactual:   "
        .. inspect(actual)
    )
  end
end

---@param expected any
---@param actual any
---@param message string?
function M.are.equal(expected, actual, message)
  if expected ~= actual then
    fail(
      (message or "values differ")
        .. "\nexpected: "
        .. inspect(expected)
        .. "\nactual:   "
        .. inspect(actual)
    )
  end
end

M.same = M.are.same
M.equal = M.are.equal

M.are_not = {}

---@param unexpected any
---@param actual any
---@param message string?
function M.are_not.equal(unexpected, actual, message)
  if unexpected == actual then
    fail((message or "values should differ") .. "\nboth: " .. inspect(actual))
  end
end

---@param value any
---@param message string?
function M.is_nil(value, message)
  if value ~= nil then
    fail((message or "expected nil") .. ", got " .. inspect(value))
  end
end

---@param value any
---@param message string?
function M.is_true(value, message)
  if value ~= true then
    fail((message or "expected true") .. ", got " .. inspect(value))
  end
end

---@param value any
---@param message string?
function M.is_false(value, message)
  if value ~= false then
    fail((message or "expected false") .. ", got " .. inspect(value))
  end
end

---@param value any
---@param message string?
function M.is_truthy(value, message)
  if not value then
    fail((message or "expected truthy") .. ", got " .. inspect(value))
  end
end

M.is = {}

---@param expected number
---@param actual number
---@param tolerance number?
---@param message string?
function M.is.near(expected, actual, tolerance, message)
  tolerance = tolerance or 1e-9
  if math.abs(expected - actual) > tolerance then
    fail(
      (message or "values differ")
        .. "\nexpected: "
        .. inspect(expected)
        .. " +/- "
        .. inspect(tolerance)
        .. "\nactual:   "
        .. inspect(actual)
    )
  end
end

---@param fn fun()
---@param message string?
function M.has_error(fn, message)
  local ok = pcall(fn)
  if ok then
    fail(message or "expected the function to raise an error")
  end
end

return M
