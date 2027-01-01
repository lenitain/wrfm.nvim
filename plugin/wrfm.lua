if vim.g.loaded_wrfm then
  return
end
vim.g.loaded_wrfm = true

local wrfm = require("wrfm")

wrfm._apply_highlight()
vim.api.nvim_create_autocmd("ColorScheme", {
  callback = function()
    wrfm._apply_highlight()
  end,
})

local function find_by_id(id)
  for _, wireframe in ipairs(wrfm.get_wireframes()) do
    if wireframe.id == id then
      return wireframe
    end
  end
  return nil
end

vim.api.nvim_create_user_command("Wrfm", function(event)
  local path = event.args ~= "" and vim.fs.normalize(vim.fn.expand(event.args))
    or vim.api.nvim_buf_get_name(0)
  if path == "" then
    error("wrfm: no file argument and current buffer is unnamed", 0)
  end
  local id = "file:" .. path
  local existing = find_by_id(id)
  if existing then
    existing:render()
    return
  end
  wrfm.from_file(path, { id = id, border = true }):render()
end, {
  nargs = "?",
  complete = "file",
  desc = "Display a .wrfm wireframe in a floating window",
})

vim.api.nvim_create_user_command("WrfmClear", function(event)
  wrfm.clear(event.args ~= "" and event.args or nil)
end, {
  nargs = "?",
  desc = "Clear wrfm wireframes (all of them, or one id)",
})
