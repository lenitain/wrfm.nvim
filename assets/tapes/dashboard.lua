-- Draws the start-screen dashboard used by assets/tapes/demo.tape: the teapot
-- wireframe spinning as a logo above a LazyVim-style menu and plugin footer.
--
-- Loaded with:
--   nvim -c 'lua dofile("assets/tapes/dashboard.lua")'
-- from the repository root; the current working directory resolves the model.

local wrfm = require("wrfm")

local ICON_NEW = "\u{2726}"
local ICON_FIND = "\u{f002}"
local ICON_QUIT = "\u{f011}"

local LOGO_WIDTH = 52
local LOGO_HEIGHT = 28
local LOGO_TOP = 3
-- The auto-fit frames the model into half the canvas height; pulling the
-- camera closer fills the canvas the way a dashboard logo wants.
local LOGO_DISTANCE = 1.2

local function center(text, cols)
  local padding = math.max(math.floor((cols - vim.fn.strdisplaywidth(text)) / 2), 0)
  return string.rep(" ", padding) .. text
end

local function plugin_footer()
  local ok, lazy = pcall(require, "lazy")
  if not ok then
    return nil
  end
  local stats = lazy.stats()
  local ms = (stats.times and stats.times.LazyDone) or stats.startuptime or 0
  return ("\u{26a1} %d/%d plugins loaded in %.2fms"):format(stats.loaded, stats.count, ms)
end

local function draw_buffer(cols, rows)
  local menu = {
    { ICON_NEW, "New file", "n" },
    { ICON_FIND, "Find file", "f" },
    { ICON_QUIT, "Quit", "q" },
  }
  local lines = {}
  for i = 1, rows do
    lines[i] = ""
  end
  local top = math.max(rows - 8, 1)
  local footer_row
  for i, item in ipairs(menu) do
    lines[top + (i - 1) * 2] = center(("%s %-12s [%s]"):format(item[1], item[2], item[3]), cols)
  end
  local footer = plugin_footer()
  if footer then
    footer_row = top + #menu * 2
    lines[footer_row] = center(footer, cols)
  end
  vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)

  vim.api.nvim_set_hl(0, "WrfmDashboardFooter", { fg = "#d8a657" })
  if footer_row then
    local line = lines[footer_row]
    vim.api.nvim_buf_set_extmark(0, vim.api.nvim_create_namespace("wrfm-dashboard"), footer_row - 1, 0, {
      end_col = #line,
      hl_group = "WrfmDashboardFooter",
    })
  end
end

local function setup()
  local cols, rows = vim.o.columns, vim.o.lines
  -- Recording-session geometry: the smaller canvas keeps the inline preview
  -- centred over the teapot source's text columns, and the shorter distance
  -- frames models closer than auto-fit inside the float and inline canvases.
  -- The dashboard logo pins its own width, height and distance below.
  wrfm.setup({
    default_width = 60,
    default_height = 20,
    default_distance = 1.5,
  })
  draw_buffer(cols, rows)

  -- Hide the editor chrome while the dashboard is on screen; :edit brings it
  -- back via the BufLeave hook below.
  vim.o.laststatus = 0
  vim.wo.number = false
  vim.wo.relativenumber = false
  vim.wo.signcolumn = "no"
  vim.wo.cursorline = false

  local x = math.floor((cols - LOGO_WIDTH) / 2)
  local logo = wrfm.from_file("assets/wrfm_files/utah-teapot.wrfm", {
    id = "dashboard-logo",
    width = LOGO_WIDTH,
    height = LOGO_HEIGHT,
    distance = LOGO_DISTANCE,
    border = false,
    ignore_max_size = true,
    watch = false,
  })
  logo:render()
  logo:move(x, LOGO_TOP)

  local buf = vim.api.nvim_get_current_buf()
  vim.keymap.set("n", "n", "<cmd>enew<cr>", { buffer = buf, silent = true })
  vim.keymap.set("n", "f", ":edit ", { buffer = buf, silent = true })
  vim.keymap.set("n", "q", "<cmd>qa<cr>", { buffer = buf, silent = true })

  vim.api.nvim_create_autocmd("BufLeave", {
    buffer = buf,
    once = true,
    callback = function()
      vim.o.laststatus = 3
      vim.wo.number = true
      vim.wo.relativenumber = true
      vim.wo.signcolumn = "yes"
      vim.wo.cursorline = true
    end,
  })
end

vim.api.nvim_create_autocmd("VimEnter", { once = true, callback = setup })
