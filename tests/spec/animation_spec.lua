local assert = require("tests.assert")
local helpers = require("tests.helpers")
local api = vim.api
local wrfm = require("wrfm")

local cube_path = helpers.fixture_model("cube")

describe("animation", function()
  before_each(function()
    helpers.prepare()
  end)

  after_each(function()
    wrfm.clear()
    helpers.restore_env()
  end)

  it("advances a float frame and toggles with set_spin", function()
    local wireframe = wrfm.from_file(cube_path, {
      width = 24,
      height = 8,
      spin = true,
      spin_speed = 0.3,
    })
    wireframe:render()
    local function frame()
      return table.concat(api.nvim_buf_get_lines(wireframe.bufnr, 0, -1, false), "\n")
    end
    local first = frame()
    assert.is_truthy(
      vim.wait(600, function()
        return frame() ~= first
      end),
      "spin repaints frames"
    )

    wireframe:set_spin(false)
    local frozen = frame()
    vim.wait(120)
    assert.are.equal(frozen, frame(), "set_spin(false) stops repainting")

    wireframe:set_spin(true)
    assert.is_truthy(
      vim.wait(600, function()
        return frame() ~= frozen
      end),
      "set_spin(true) restarts the timer"
    )
    wireframe:clear()
  end)

  it("stays static when spin is false", function()
    local wireframe = wrfm.from_file(cube_path, {
      width = 24,
      height = 8,
      spin = false,
      spin_speed = 0.3,
    })
    wireframe:render()
    local function frame()
      return table.concat(api.nvim_buf_get_lines(wireframe.bufnr, 0, -1, false), "\n")
    end
    local first = frame()
    vim.wait(150)
    assert.are.equal(first, frame())
    wireframe:clear()
  end)

  it("updates inline virtual lines while spinning", function()
    local buf = helpers.show_buffer()
    local wireframe = wrfm.from_file(cube_path, {
      buffer = buf,
      width = 20,
      height = 6,
      spin = true,
      spin_speed = 0.3,
    })
    wireframe:render()
    local function frame()
      local lines = helpers.virt_lines(buf)
      return lines and table.concat(lines, "\n") or ""
    end
    local first = frame()
    assert.is_truthy(vim.wait(600, function()
      return frame() ~= first
    end))
    wireframe:clear()
  end)
end)
