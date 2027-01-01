-- Highlight config: hex color vs theme-group link, validation, ColorScheme
-- re-apply, and live recolor without re-rendering.
local assert = require("tests.assert")
local helpers = require("tests.helpers")
local api = vim.api
local wrfm = require("wrfm")
local hl = require("wrfm.highlight")

local cube_path = helpers.fixture_model("cube")

-- nvim_get_hl(link=true) shows the raw definition (a `link` field for linked
-- groups); link=false resolves it to effective attributes.
local function raw_def()
  return api.nvim_get_hl(0, { name = "WrfmPreview", link = true })
end

local function eff_def()
  return api.nvim_get_hl(0, { name = "WrfmPreview", link = false })
end

describe("highlight", function()
  before_each(function()
    helpers.prepare()
    wrfm.setup({ highlight = "Yellow" })
  end)

  after_each(function()
    wrfm.clear()
    helpers.restore_env()
  end)

  it("config default links the theme Yellow group", function()
    assert.are.equal("Yellow", wrfm.config.highlight)
    assert.are.equal("Yellow", raw_def().link)
  end)

  it("hex color paints a literal foreground", function()
    wrfm.setup({ highlight = "#ff8800" })
    assert.are.equal(0xff8800, eff_def().fg)
    assert.is_nil(raw_def().link)
  end)

  it("group name links the configured theme group", function()
    wrfm.setup({ highlight = "Function" })
    assert.are.equal("Function", raw_def().link)
  end)

  it("explicit config survives a ColorScheme switch", function()
    wrfm.setup({ highlight = "PreProc" })
    api.nvim_exec_autocmds("ColorScheme", {})
    assert.are.equal("PreProc", raw_def().link)

    wrfm.setup({ highlight = "#00ff88" })
    api.nvim_exec_autocmds("ColorScheme", {})
    assert.are.equal(0x00ff88, eff_def().fg)
  end)

  it("recolors a live wireframe without re-rendering", function()
    local wireframe = wrfm.from_file(cube_path, { width = 20, height = 6, spin = false })
    wireframe:render()
    local win = wireframe.winid
    assert.is_truthy(win and api.nvim_win_is_valid(win))

    wrfm.setup({ highlight = "#ff8800" })
    api.nvim_exec_autocmds("ColorScheme", {})
    assert.are.equal(0xff8800, eff_def().fg)
    assert.is_true(api.nvim_win_is_valid(win), "wireframe stays on screen during recolor")
    wireframe:clear()
  end)

  it("fallback apply does not override a theme's own definition", function()
    api.nvim_set_hl(0, "WrfmPreview", { link = "Identifier" })
    hl.apply("PreProc", { force = false })
    assert.are.equal("Identifier", raw_def().link)
    hl.apply("PreProc", { force = true })
    assert.are.equal("PreProc", raw_def().link)
  end)

  it("rejects malformed highlight values without changing config", function()
    assert.has_error(function()
      wrfm.setup({ highlight = "#12" })
    end)
    assert.has_error(function()
      wrfm.setup({ highlight = "#1234567" })
    end)
    assert.has_error(function()
      wrfm.setup({ highlight = "#gggggg" })
    end)
    assert.has_error(function()
      wrfm.setup({ highlight = 42 })
    end)
    assert.are.equal("Yellow", wrfm.config.highlight)
    wrfm.setup({ fps = 30 })
    assert.are.equal(30, wrfm.config.fps)
  end)
end)
