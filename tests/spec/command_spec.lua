local assert = require("tests.assert")
local helpers = require("tests.helpers")
local api = vim.api
local wrfm = require("wrfm")

local cube_path = helpers.fixture_model("cube")
local cube_text = helpers.fixture(helpers.fixture_cube())

describe("commands", function()
  before_each(function()
    helpers.prepare()
  end)

  after_each(function()
    wrfm.clear()
    helpers.restore_env()
  end)

  it(":Wrfm displays a file and reuses its id", function()
    vim.cmd("Wrfm " .. vim.fn.fnameescape(cube_path))
    local wireframes = wrfm.get_wireframes()
    assert.are.equal(1, #wireframes)
    assert.are.equal("file:" .. cube_path, wireframes[1].id)
    assert.is_truthy(wireframes[1].winid and api.nvim_win_is_valid(wireframes[1].winid))

    vim.cmd("Wrfm " .. vim.fn.fnameescape(cube_path))
    assert.are.equal(1, #wrfm.get_wireframes())

    vim.cmd("WrfmClear")
    assert.are.equal(0, #wrfm.get_wireframes())
  end)

  it(":Wrfm with no argument errors on an unnamed buffer", function()
    api.nvim_win_set_buf(0, api.nvim_create_buf(false, true))
    assert.has_error(function()
      vim.cmd("Wrfm")
    end)
  end)

  it(":WrfmClear with an id clears only that wireframe", function()
    local first = wrfm.from_string(cube_text, {
      id = "aaa",
      width = 10,
      height = 4,
      spin = false,
    })
    local second = wrfm.from_string(cube_text, {
      id = "bbb",
      width = 10,
      height = 4,
      spin = false,
    })
    first:render()
    second:render()

    vim.cmd("WrfmClear aaa")
    local remaining = wrfm.get_wireframes()
    assert.are.equal(1, #remaining)
    assert.are.equal("bbb", remaining[1].id)

    vim.cmd("WrfmClear")
    assert.are.equal(0, #wrfm.get_wireframes())
  end)
end)
