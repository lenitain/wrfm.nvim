-- Display target behavior: float windows, inline virtual lines, raw frames,
-- geometry updates, and lifecycle cleanup.
local assert = require("tests.assert")
local helpers = require("tests.helpers")
local api = vim.api
local wrfm = require("wrfm")

local cube_path = helpers.fixture_model("cube")
local cube_text = helpers.fixture(helpers.fixture_cube())

describe("display", function()
  before_each(function()
    helpers.prepare()
  end)

  after_each(function()
    wrfm.clear()
    helpers.restore_env()
  end)

  it("loads files and strings into registered wireframes", function()
    local file_wireframe = wrfm.from_file(cube_path, {
      id = "cube-file",
      width = 20,
      height = 6,
      spin = false,
    })
    assert.are.equal(cube_path, file_wireframe.path)
    assert.are.equal("cube-file", file_wireframe.id)

    local string_wireframe = wrfm.from_string(cube_text, {
      id = "cube-text",
      width = 20,
      height = 6,
      spin = false,
    })
    assert.is_nil(string_wireframe.path)
    assert.are.equal(2, #wrfm.get_wireframes())

    wrfm.clear("cube-text")
    local remaining = wrfm.get_wireframes()
    assert.are.equal(1, #remaining)
    assert.are.equal("cube-file", remaining[1].id)

    wrfm.clear()
    assert.are.equal(0, #wrfm.get_wireframes())

    local generated = wrfm.from_string(cube_text, { spin = false })
    assert.is_truthy(generated.id:match("^wrfm%-%d+$"))
  end)

  it("rejects invalid sources and options", function()
    assert.has_error(function()
      wrfm.from_file("/no/such/model.wrfm")
    end)
    assert.has_error(function()
      wrfm.from_file(cube_path, { bogus = true })
    end)
    assert.has_error(function()
      wrfm.from_string(cube_text, { width = 0 })
    end)
    assert.has_error(function()
      wrfm.from_string(cube_text, { fov = 200 })
    end)
    assert.has_error(function()
      wrfm.from_string(cube_text, { spin = "yes" })
    end)
    assert.has_error(function()
      wrfm.from_string(cube_text, {
        buffer = api.nvim_get_current_buf(),
        window = api.nvim_get_current_win(),
        spin = false,
      })
    end)
    assert.has_error(function()
      wrfm.from_string(cube_text, { window = 99999, spin = false })
    end)
    local dead = api.nvim_create_buf(false, true)
    api.nvim_buf_delete(dead, { force = true })
    assert.has_error(function()
      wrfm.from_string(cube_text, { buffer = dead, spin = false })
    end)
    assert.has_error(function()
      wrfm.setup({ bogus = true })
    end)
  end)

  it("uses configured defaults", function()
    wrfm.setup({ default_width = 30, default_height = 10, spin = false })
    local wireframe = wrfm.from_file(cube_path)
    wireframe:render()
    local config = api.nvim_win_get_config(wireframe.winid)
    assert.are.equal(30, config.width)
    assert.are.equal(10, config.height)
    wireframe:clear()
  end)

  it("renders a centered non-focusable float and can clear and reopen", function()
    local wireframe = wrfm.from_file(cube_path, {
      id = "float-basic",
      width = 40,
      height = 12,
      spin = false,
    })
    wireframe:render()
    assert.is_truthy(wireframe.winid and api.nvim_win_is_valid(wireframe.winid))
    local config = api.nvim_win_get_config(wireframe.winid)
    assert.are.equal("editor", config.relative)
    assert.are.equal(40, config.width)
    assert.are.equal(12, config.height)
    assert.is_false(config.focusable)
    assert.is_true(config.col > 0 and config.row > 0)
    assert.are.equal(wireframe.bufnr, api.nvim_win_get_buf(wireframe.winid))
    assert.are.equal("nofile", api.nvim_get_option_value("buftype", { buf = wireframe.bufnr }))
    assert.is_false(api.nvim_get_option_value("modifiable", { buf = wireframe.bufnr }))
    assert.are.equal(12, #api.nvim_buf_get_lines(wireframe.bufnr, 0, -1, false))
    assert.is_true(helpers.braille_cells(wireframe.bufnr) > 20)
    assert.is_true(api.nvim_get_current_win() ~= wireframe.winid)

    wireframe:clear()
    assert.is_nil(wireframe.winid)
    assert.is_nil(wireframe.bufnr)
    assert.are.equal(1, #wrfm.get_wireframes())

    wireframe:render()
    assert.is_truthy(wireframe.winid and api.nvim_win_is_valid(wireframe.winid))
    wireframe:clear()
  end)

  it("supports explicit position, move, and geometry updates", function()
    local wireframe = wrfm.from_file(cube_path, {
      width = 40,
      height = 12,
      x = 1,
      y = 2,
      spin = false,
    })
    wireframe:render()
    local config = api.nvim_win_get_config(wireframe.winid)
    assert.are.equal(1, config.col)
    assert.are.equal(2, config.row)

    wireframe:move(5, 3)
    config = api.nvim_win_get_config(wireframe.winid)
    assert.are.equal(5, config.col)
    assert.are.equal(3, config.row)

    wireframe:render({ width = 20, height = 6 })
    config = api.nvim_win_get_config(wireframe.winid)
    assert.are.equal(20, config.width)
    assert.are.equal(6, config.height)
    assert.are.equal(5, config.col)
    assert.are.equal(3, config.row)
    assert.are.equal(6, #api.nvim_buf_get_lines(wireframe.bufnr, 0, -1, false))

    wireframe:render({ width = 10, height = 4, x = 2, y = 1 })
    config = api.nvim_win_get_config(wireframe.winid)
    assert.are.equal(10, config.width)
    assert.are.equal(4, config.height)
    assert.are.equal(2, config.col)
    assert.are.equal(1, config.row)
  end)

  it("clamps the canvas to the editor bounds", function()
    local wireframe = wrfm.from_file(cube_path, {
      width = 999,
      height = 999,
      spin = false,
    })
    wireframe:render()
    local config = api.nvim_win_get_config(wireframe.winid)
    assert.are.equal(120, config.width)
    assert.are.equal(39, config.height)
    wireframe:clear()
  end)

  it("recenters a centered float on VimResized", function()
    local wireframe = wrfm.from_file(cube_path, { width = 40, height = 12, spin = false })
    wireframe:render()
    local config = api.nvim_win_get_config(wireframe.winid)
    assert.are.equal(40, config.col)
    assert.are.equal(13, config.row)

    vim.o.columns = 100
    vim.o.lines = 30
    api.nvim_exec_autocmds("VimResized", {})
    assert.is_truthy(
      vim.wait(300, function()
        local current = api.nvim_win_get_config(wireframe.winid)
        return current.col == 30 and current.row == 8
      end),
      "float recenters after terminal resize"
    )
  end)

  it("anchors a float inside a window and clears when its buffer changes", function()
    local anchor = api.nvim_get_current_win()
    local dashboard = api.nvim_create_buf(false, true)
    api.nvim_win_set_buf(anchor, dashboard)

    local wireframe = wrfm.from_file(cube_path, {
      window = anchor,
      width = 20,
      height = 6,
      y = 2,
      spin = false,
    })
    wireframe:render()
    local config = api.nvim_win_get_config(wireframe.winid)
    local anchor_width = api.nvim_win_get_width(anchor)
    assert.are.equal("win", config.relative)
    assert.are.equal(anchor, config.win)
    assert.are.equal(2, config.row)
    assert.are.equal(math.floor((anchor_width - 20) / 2), config.col)
    assert.are.equal(20, config.width)
    assert.are.equal(6, config.height)

    local other = api.nvim_create_buf(false, true)
    api.nvim_win_set_buf(anchor, other)
    assert.is_truthy(
      vim.wait(300, function()
        return wireframe.winid == nil
      end),
      "anchor buffer change clears the float"
    )
    assert.is_false(wireframe._rendered)
  end)

  it("clears state when a float window is closed externally", function()
    local wireframe = wrfm.from_file(cube_path, { width = 20, height = 6, spin = false })
    wireframe:render()
    api.nvim_win_close(wireframe.winid, true)
    assert.is_truthy(vim.wait(300, function()
      return wireframe.winid == nil
    end))
    assert.is_false(wireframe._rendered)
  end)

  it("paints inline virtual lines without touching buffer text", function()
    local buf = helpers.show_buffer()
    local wireframe = wrfm.from_file(cube_path, {
      id = "inline-basic",
      buffer = buf,
      x = 3,
      y = 0,
      width = 20,
      height = 6,
      spin = false,
    })
    wireframe:render()
    local lines, details, mark = helpers.virt_lines(buf)
    assert.is_truthy(lines, "inline extmark exists")
    assert.are.equal(6, #lines)
    assert.is_true(lines[1]:match("^   ") ~= nil, "column offset is leading spaces")
    local joined = table.concat(lines, "\n")
    assert.is_truthy(joined:find("\226\160", 1, true), "braille dots are painted")
    assert.is_true(details.virt_lines_above)
    assert.are.equal(0, mark[2])
    assert.are.same({ "" }, api.nvim_buf_get_lines(buf, 0, -1, false))

    wireframe:clear()
    assert.are.equal(0, #helpers.inline_extmarks(buf))
  end)

  it("moves and resizes inline displays", function()
    local buf = helpers.show_buffer({ "alpha", "beta", "gamma" })
    local wireframe = wrfm.from_file(cube_path, {
      buffer = buf,
      x = 1,
      y = 1,
      width = 20,
      height = 6,
      spin = false,
    })
    wireframe:render()
    local lines, details, mark = helpers.virt_lines(buf)
    assert.are.equal(1, mark[2])
    assert.is_true(details.virt_lines_above)
    assert.are.equal(6, #lines)

    wireframe:move(2, 3) -- y == line_count appends after the last line
    lines, details, mark = helpers.virt_lines(buf)
    assert.are.equal(2, mark[2])
    assert.is_false(details.virt_lines_above)
    assert.is_true(lines[1]:match("^  ") ~= nil)

    wireframe:render({ width = 10, height = 4, x = 0, y = 0 })
    lines, details, mark = helpers.virt_lines(buf)
    assert.are.equal(4, #lines)
    assert.are.equal(0, mark[2])
    assert.is_true(details.virt_lines_above)
    assert.are.equal("alpha", api.nvim_buf_get_lines(buf, 0, 1, false)[1])
  end)

  it("rejects invalid inline targets and clears deleted buffers", function()
    local buf = helpers.show_buffer({ "only line" })
    local invalid = wrfm.from_file(cube_path, {
      buffer = buf,
      y = 5,
      width = 10,
      height = 4,
      spin = false,
    })
    assert.has_error(function()
      invalid:render()
    end)

    local buf2 = helpers.show_buffer()
    local wireframe = wrfm.from_file(cube_path, {
      buffer = buf2,
      width = 10,
      height = 4,
      spin = false,
    })
    wireframe:render()
    api.nvim_buf_delete(buf2, { force = true })
    api.nvim_exec_autocmds("BufEnter", {})
    assert.is_truthy(
      vim.wait(300, function()
        return wireframe._rendered == false
      end),
      "deleted inline buffer clears the display"
    )
  end)

  it("produces raw frame text without mutating the canvas", function()
    local wireframe = wrfm.from_string(cube_text, { width = 40, height = 12, spin = false })
    local lines = wireframe:frame()
    assert.are.equal(12, #lines)
    local chars = 0
    for _, line in ipairs(lines) do
      chars = chars + vim.fn.strchars(line)
    end
    assert.is_true(chars > 20)

    local small = wireframe:frame({ width = 20, height = 6 })
    assert.are.equal(6, #small)
    assert.are.equal(12, #wireframe:frame(), "frame override does not mutate the canvas")
    assert.is_nil(wireframe.winid)
  end)
end)
