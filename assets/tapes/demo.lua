-- Demo harness for assets/tapes/demo.tape.
--
-- Loaded with:
--   nvim -c 'lua dofile("assets/tapes/demo.lua")'
-- from the repository root; the current working directory resolves the model.
-- It creates a readable scratch buffer and exposes `DemoInline()` so the tape
-- can type short commands.

local wrfm = require("wrfm")

local function setup()
  wrfm.setup({
    highlight = "#d8a657",
    fps = 30,
    spin_speed = 0.03,
    distance = 1.2,
    default_width = 44,
    default_height = 18,
  })

  local lines = {
    "wrfm.nvim",
    "",
    "Display .wrfm 3D models as spinning braille art in Neovim.",
    "",
    "  :Wrfm <file>        floating viewer",
    "  :lua DemoInline()   inline in this buffer",
    "",
  }
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.api.nvim_win_set_buf(0, buf)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].modifiable = false
  vim.wo.number = false
  vim.wo.relativenumber = false
  vim.wo.wrap = false

  _G.DemoInline = function()
    if _G.demo_inline then
      _G.demo_inline:clear()
    end
    _G.demo_inline = wrfm.from_file("assets/wrfm_files/utah-teapot.wrfm", {
      id = "inline-demo",
      buffer = vim.api.nvim_get_current_buf(),
      width = 44,
      height = 18,
      x = 6,
      y = 7,
    })
    _G.demo_inline:render()
  end
end

if vim.v.vim_did_enter == 1 then
  setup()
else
  vim.api.nvim_create_autocmd("VimEnter", { once = true, callback = setup })
end
