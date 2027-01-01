vim.opt.runtimepath:prepend(vim.fn.getcwd())
vim.o.shada = ""
vim.o.history = 0

local harness = require("tests.harness")

describe = harness.describe
it = harness.it
before_each = harness.before_each
after_each = harness.after_each
pending = harness.pending

require("tests.spec.api_spec")
require("tests.spec.e2e_spec")
require("tests.spec.highlight_spec")
require("tests.spec.inline_spec")
require("tests.spec.oracle_spec")
require("tests.spec.parser_spec")
require("tests.spec.renderer_spec")

-- A stray `:q`/`:wq` in a test must not let the process exit 0 before the
-- summary is printed.
local finished = false
vim.api.nvim_create_autocmd("VimLeavePre", {
  callback = function()
    if not finished then
      vim.cmd("cquit 1")
    end
  end,
})

if harness.run() then
  finished = true
  vim.cmd("qa!")
else
  finished = true
  vim.cmd("cquit 1")
end
