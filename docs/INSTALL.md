# Installing wrfm.nvim

This document owns installation, configuration, verification, upgrades, uninstallation, development, and troubleshooting. User-visible behavior lives in [SPEC.md]; field defaults live in [PROTOCOL.md]; architecture lives in [DESIGN.md].

## Prerequisites

- Neovim 0.11 or newer.
- A terminal and font covering the Unicode Braille Patterns block (U+2800–U+28FF); output is plain UTF-8, so no image protocol or passthrough is needed.
- The optional `wrfm` CLI is used only by `just golden` and the `WRFM_ORACLE_MODELS` live oracle test; the plugin runtime never invokes it.
- For a checkout: `git`, `nvim`, `just`, and StyLua v2.6.0 for formatting checks.

Implementation: [plugin/wrfm.lua], [Justfile].

## Install

**lazy.nvim**

```lua
{ "lenitain/wrfm.nvim", opts = {} }
```

**pckr.nvim**

```lua
use { "lenitain/wrfm.nvim", config = function() require("wrfm").setup({}) end }
```

**mini.deps**

```lua
add({ source = "lenitain/wrfm.nvim" })
later(function() require("wrfm").setup({}) end)
```

**Manual:** add the checkout root to Neovim's `runtimepath` so `lua/` and `plugin/` are loaded. `plugin/wrfm.lua` registers `:Wrfm` and `:WrfmClear`, applies the configured highlight, and installs the `ColorScheme` hook. There is no build step and no generated file.

Implementation: [plugin/wrfm.lua].

## Configure

`setup()` is optional; all defaults live in [PROTOCOL.md]. Configuration is a `require("wrfm").setup({ ... })` call in Neovim configuration or in the plugin manager's `opts` table:

```lua
require("wrfm").setup({
  highlight = "#d8a657",
  fps = 30,
  default_width = 44,
  default_height = 18,
})
```

`setup()` validates supplied keys and values before merging into `wrfm.config`; unknown keys and invalid values raise. Because Lua omits nil entries, `setup({ distance = nil })` leaves an existing `distance` unchanged; assign `require("wrfm").config.distance = nil` to return to auto-fit.

Field reference: [PROTOCOL.md].

## Check that it works

1. Start `nvim` and run `:Wrfm path/to/model.wrfm`; a centered rounded floating window opens with rotating braille art, and `:WrfmClear` closes it.
2. Run an inline display in a buffer, for example `:lua require("wrfm").from_file("path/to/model.wrfm", { buffer = vim.api.nvim_get_current_buf(), width = 40, height = 12 }):render()`; braille rows appear below the current buffer line and the buffer text stays unchanged.
3. `:lua print(#(require("wrfm").get_wireframes()))` reports the registered wireframe count; `:WrfmClear` reduces it to zero.
4. From a checkout, `just test` runs the headless suite and `just lint` checks formatting.

Implementation: [plugin/wrfm.lua], [init.lua], [Justfile].

## Upgrade and uninstall

Update the plugin through its package manager and restart Neovim; the API is pre-1.0, so check [CHANGELOG.md] for breaking changes. There is no stored state or migration step. To uninstall, remove the plugin entry and any `require("wrfm").setup` call, or delete copied `lua/` and `plugin/` files from `runtimepath`; no cache or state files exist.

## Development

| Command | Action |
| --- | --- |
| `just test` | Run `nvim --headless -u NONE -l tests/run.lua`. |
| `just lint` | Run `stylua --check .`. |
| `just format` | Run `stylua .`. |
| `just golden` | Regenerate `tests/fixtures/golden/*.txt` from the installed `wrfm` CLI. |

Golden fixtures are committed, so the test suite is hermetic. `WRFM_ORACLE_MODELS=<dir>` enables the opt-in live comparison against the `wrfm` CLI. CI runs the test suite on Neovim `stable` and `nightly` and checks formatting with StyLua v2.6.0. The README demo is recorded with `vhs assets/tapes/demo.tape`.

Implementation: [Justfile], [tests/run.lua], [.stylua.toml].

## Troubleshoot

| Symptom | Cause and action |
| --- | --- |
| Art is blank, boxes, or missing dots | The terminal or font lacks Unicode braille glyphs; use a font covering U+2800–U+28FF. |
| `wrfm: no file argument and current buffer is unnamed` | Pass a file to `:Wrfm` or name the current buffer. |
| `wrfm: cannot read '<path>': <reason>` | Fix the path or file permissions; no wireframe was created. |
| `wrfm.setup: unknown option '<key>'` or `wrfm: <field> must be ...` | Fix the configuration key or value; see [PROTOCOL.md]. |
| `wrfm: window is not valid`, `wrfm: buffer is not valid`, or `wrfm: line N is out of range (buffer has M lines)` | Pass a current window or buffer and a valid insertion line; see [PROTOCOL.md]. |
| Animation is frozen | `spin` is false, or the target is hidden in another tab; call `set_spin(true)` and show the target in the active tab. |
| Source edits are not shown | A wireframe is a static snapshot; create and render a new wireframe from the updated file. |

Reference: [PROTOCOL.md].

[SPEC.md]: SPEC.md
[PROTOCOL.md]: PROTOCOL.md
[DESIGN.md]: DESIGN.md
[CHANGELOG.md]: CHANGELOG.md
[init.lua]: ../lua/wrfm/init.lua
[plugin/wrfm.lua]: ../plugin/wrfm.lua
[Justfile]: ../Justfile
[.stylua.toml]: ../.stylua.toml
[tests/run.lua]: ../tests/run.lua
