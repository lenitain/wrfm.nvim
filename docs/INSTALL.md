# Installing wrfm.nvim

This document owns the operations that install, configure, verify, upgrade, uninstall, package, develop, and troubleshoot `wrfm.nvim`. User-visible behavior lives in [SPEC.md]; field definitions live in [PROTOCOL.md]; architecture and decisions live in [DESIGN.md].

## Prerequisites

- Neovim 0.11.0 or newer. `:checkhealth wrfm` reports `Neovim X.Y.Z is too old; wrfm needs >= 0.11` below this floor.
- A terminal and font that can display the Unicode Braille Patterns block (U+2800–U+28FF). Braille is ordinary UTF-8 text, so the plugin works over SSH, tmux, and tty; no image protocol, passthrough, or terminal-specific configuration is required.
- For running from a checkout: `git`, `nvim`, and optionally `just`; `stylua` for formatting checks; the `wrfm` CLI only when regenerating golden fixtures with `just golden` or running the opt-in live oracle test with `WRFM_ORACLE_MODELS`. The plugin runtime never invokes the `wrfm` CLI.

Implementation: [health.lua], [Justfile].

## Install

**lazy.nvim**

```lua
{
  "lenitain/wrfm.nvim",
  opts = {},
}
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

**Manual install:** place `lua/`, `plugin/`, and `ftdetect/` on Neovim's `runtimepath`, for example under `~/.local/share/nvim/site/`. `plugin/wrfm.lua` registers the user commands, applies the initial `WrfmPreview` highlight, registers the `ColorScheme` hook, and arms the integration hooks when Neovim loads plugins; `ftdetect/wrfm.lua` maps the `.wrfm` extension to `filetype=wrfm`. The `docs/`, `tests/`, and `assets/` directories are project material and are not part of the Neovim runtime tree. There is no build step and no LuaRocks package in this checkout.

Implementation: [plugin/wrfm.lua], [ftdetect/wrfm.lua].

## Configure

`wrfm.nvim` has no configuration file of its own. Configuration is a `require("wrfm").setup({ ... })` call in Neovim configuration or the `opts` table of the plugin manager. `setup()` is optional; every option has a default, and `wrfm.config` holds the active values even when `setup()` is never called.

`setup()` merges options into `wrfm.config`, validates unknown keys and the values it knows, and may be called again to change options. [PROTOCOL.md] lists every key, type, default, and validation rule. Unknown option keys, unknown integration options, removed keys, malformed highlight values, invalid `default_overflow`/`default_z_order`, and `default_fov` outside 0.1–179.9 raise from `setup()`. `setup()` cannot un-set `integrations.wrfm.at` once it has a value because Lua tables drop nil entries; assign `require("wrfm").config.integrations.wrfm.at = nil` directly or restart Neovim to return to the unplaced state.

Auto-attach on `.wrfm` buffers is off by default (`integrations.wrfm.enabled = false`) and needs both halves of the rendering precondition: `enabled = true` and a placement in `integrations.wrfm.at` (`"cursor"` or `{ line = <int>, col = <int> }`). Enabling it without a placement warns once and attaches nothing.

A typical opt-in setup:

```lua
require("wrfm").setup({
  highlight = "#ff8800",
  integrations = {
    wrfm = {
      enabled = true,
      at = "cursor",
      mode = "overlay",
    },
  },
})
```

For programmatic use, `require("wrfm").from_file(path, options)` returns a model and `require("wrfm").attach(bufnr, opts)` attaches an inline preview; see [SPEC.md] and [PROTOCOL.md].

Implementation: [init.lua], [PROTOCOL.md].

## Check that it works

Run `nvim` and verify these paths:

1. `:Wrfm path/to/model.wrfm` opens a centered floating viewer with the model filename in its title; `:WrfmList` shows one line for the viewer with mode `float`, and `:WrfmClear` closes it.
2. `:WrfmReport` opens a floating diagnostic report containing `neovim:`, `platform:`, configuration lines, `models: N live` (or `models: none live`), model snapshots, `resources: active spin timers=N file watchers=N`, and the `wrfm CLI` line.
3. `:checkhealth wrfm` reports successful version, render pipeline, parser, and `uv timers available (auto-spin)` checks. `wrfm CLI not on PATH` is a warning only; the plugin runtime does not call the CLI, and `just golden` plus the opt-in `WRFM_ORACLE_MODELS` live test are the only consumers.
4. Open a `.wrfm` file (filetype `wrfm` comes from `ftdetect/wrfm.lua`) with a buffer wide and tall enough to hold the canvas, run `:WrfmHere`, and confirm `:WrfmList` shows an `inline` model at `cursor`; the overlay paints only on existing buffer cells and leaves the buffer text unchanged, and `:WrfmDetach` removes it.
5. To verify auto-attach, configure `integrations = { wrfm = { enabled = true, at = "cursor" } }`, open a `.wrfm` buffer, confirm a preview attaches, and remove or override the integration to return to plain text.

Implementation: [plugin/wrfm.lua], [report.lua], [health.lua].

## Upgrade from 0.0.1

Version 0.0.2 changed several user-visible behaviors; the complete history is in [CHANGELOG.md].

- Inline previews paint as a `virt_text` overlay on the host buffer's real lines instead of `virt_lines` that pushed text apart. The `virt_lines_above` model option is removed.
- `integrations.wrfm.enabled` defaults to `false`; opening a `.wrfm` buffer shows plain text until the integration is enabled and given a placement with `at`. Keeping auto-attach requires `integrations = { wrfm = { enabled = true, at = "cursor" } }` or a fixed `{ line = <int>, col = <int> }`.
- `integrations.wrfm.only_render_at_cursor` and `integrations.wrfm.cursor_mode` are removed, as are the same keys on `attach()`. Replace the former with `at = "cursor"` and the latter with `at = "cursor", mode = "popup"`; `setup()` and `attach()` raise an error naming the replacement.
- `from_file({ buffer = ... })` emits a deprecation warning; move callers to `wrfm.attach(bufnr, opts)` for non-destructive previews.
- New options in 0.0.2 include `overflow`, `z_order`, `fov`/`default_fov`/`Model:set_fov()`, `highlight`/`wrfm.set_highlight()`, `pause_spin_when_unfocused`, and the `Model:footprint()` / `Model:overflows()` diagnostics.

To upgrade, update the plugin through the package manager, rewrite removed option names using the replacement messages, call `require("wrfm").setup` again when the configuration relied on old defaults, and run `:checkhealth wrfm`. There is no stored state or migration step. Exact field and message contracts: [PROTOCOL.md].

## Upgrade and downgrade

Update the plugin through the package manager and restart Neovim. The plugin writes no files outside Neovim's in-memory buffers and windows, so updating or pinning an older release changes only the loaded Lua sources; no data directory, cache, or database needs migration. Run `:checkhealth wrfm` after the update to confirm the version floor and smoke tests. Release history lives in [CHANGELOG.md].

## Uninstall

Remove the plugin entry from the package manager and any `require("wrfm").setup` call from Neovim configuration. For a manual install, delete the copied `lua/wrfm.lua`, `lua/wrfm/`, `plugin/wrfm.lua`, and `ftdetect/wrfm.lua` paths from `runtimepath`. `wrfm.nvim` creates no cache, state directory, or generated file to clean up; live models, timers, and watchers are torn down when Neovim exits.

Runtime inventory: [plugin/wrfm.lua], [ftdetect/wrfm.lua], [lua/wrfm/init.lua].

## Package layout

| Path | Loaded by | Role |
| --- | --- | --- |
| `lua/wrfm.lua` | `require("wrfm")` | Entry alias to `lua/wrfm/init.lua`. |
| `lua/wrfm/*.lua`, `lua/wrfm/utils/*.lua` | Lua `require` | Parser, renderer, model, inline preview, watcher, highlight, report, health, command support utilities. |
| `plugin/wrfm.lua` | Neovim plugin loader | User commands, initial `WrfmPreview` application, `ColorScheme` hook, integration hook arming. |
| `ftdetect/wrfm.lua` | Neovim filetype loader | Registers the `.wrfm` extension as `filetype=wrfm`. |
| `tests/`, `assets/`, `Justfile`, `.github/` | Not loaded at runtime | Test suite, demo assets, task runner recipes, CI workflows. |

There is no build artifact: Neovim loads the Lua sources directly. The `docs/` directory is the project documentation and is not required at runtime. Module ownership is described in [DESIGN.md].

## Development

Task running uses [just](https://just.systems/); formatting uses [StyLua](https://github.com/JohnnyMorganz/StyLua):

| Command | Action |
| --- | --- |
| `just test` | Run `${NVIM:-nvim} --headless -u NONE -l tests/run.lua`. |
| `just format` | Run `stylua .`. |
| `just lint` | Run `stylua --check .`. |
| `just check` | Run `just lint test`; this is the default recipe. |
| `just golden` | Regenerate `tests/fixtures/golden/*.txt` from the installed `wrfm` CLI; fails when `wrfm` is not on `PATH`. |

Tests are hermetic: golden fixtures are committed under `tests/fixtures/golden/`, so the suite does not need the `wrfm` CLI. `WRFM_SKIP_ORACLE=1` marks the golden oracle test pending; setting `WRFM_ORACLE_MODELS=<dir>` enables the opt-in live comparison against the `wrfm` CLI for every `.wrfm` file in that directory (views `30 45`, `0 0`, `90 0` at sizes `40x12` and `17x7`).

Suites live in `tests/spec/` (`api`, `e2e`, `highlight`, `inline`, `oracle`, `parser`, `renderer`), with `tests/run.lua` as the entry point, `tests/harness.lua`, `tests/assert.lua`, and `tests/helpers.lua` as shared support, and fixtures under `tests/fixtures/` (`models/` and `golden/`). The `just golden` loop regenerates fixtures for `tests/fixtures/models/*.wrfm`, views `30 45`, `0 0`, `90 0`, sizes `40x12` and `17x7`; each golden file starts with the generating command and `wrfm --version` header and strips comments, trailing whitespace, and extra rows.

CI runs two workflows on pushes to `main`, pull requests, and manual dispatch: `test.yaml` runs `nvim --headless -u NONE -l tests/run.lua` on Neovim `stable` and `nightly`; `lint.yaml` runs `stylua --check .` with StyLua v2.6.0. Formatting configuration is `.stylua.toml` (100-column lines, two-space indentation, double quotes).

Implementation: [Justfile], [tests/run.lua], [test.yaml], [lint.yaml], [.stylua.toml].

## Troubleshooting

| Symptom | Cause and action |
| --- | --- |
| Art is blank, boxes, or missing dots | The terminal or font does not provide Unicode braille glyphs; use a UTF-8 terminal font covering U+2800–U+28FF. Braille output is plain text, so no image protocol or passthrough setting is involved. |
| `:checkhealth wrfm` reports `Neovim X.Y.Z is too old; wrfm needs >= 0.11` | Upgrade Neovim to 0.11.0 or newer. |
| `:Wrfm` raises `wrfm: no file argument and current buffer is unnamed` | Pass a `.wrfm` path to `:Wrfm` or name the current buffer before running it bare. |
| `wrfm: cannot read '<path>': <reason>` | Fix the path or file permissions; no model was created. |
| A `wrfm:<line>: ...` or `wrfm: counts mismatch: ...` or `wrfm: edge N references out-of-range vertex M` error appears | The `.wrfm` source violates the grammar; see [PROTOCOL.md] for the grammar and exact messages. |
| Inline preview does not appear | Confirm rendering is enabled with `wrfm.is_enabled()`, and confirm a placement with `:WrfmList` (`at=`) or by using `:WrfmHere`. The auto-attach hook requires both `enabled = true` and `integrations.wrfm.at`; without `at` it warns once and attaches nothing. Overlay previews only paint on existing buffer rows/columns and cannot start inside wide glyphs or tab interiors. |
| Inline preview is clipped or misses text | `overflow = "clip"` crops at the canvas; `overflow = "visible"` bleeds to the footprint and drops cells with no buffer row or column. `z_order = "text"` yields visible glyph cells to the buffer; `z_order = "model"` paints over them. `listchars`-rendered whitespace is not treated as occupied. |
| Warning `wrfm: <id> overflow=... produces N overlay segments (>512); clipping to the canvas this frame` | The bleeding frame exceeded the 512-extmark cap; that frame falls back to the clipped canvas render. Reduce the canvas size or use `overflow = "clip"` to avoid the warning. |
| Hot reload does not update | Confirm `watch = true`. A parse failure keeps the last frame and warns once until valid content arrives; deleting the file keeps the last frame and stops the watcher; filesystems without `fs_event` fall back to a 2-second poll, and if polling also fails the model stays static. `:WrfmReport` shows watch state and active watcher counts. |
| `wrfm.attach: no position given; ...` or popup placement errors | Pass `at = "cursor"` or `at = { line = <int>, col = <int> }`; `mode = "popup"` requires `at = "cursor"`. `setup()` cannot clear `integrations.wrfm.at` with nil; assign `require("wrfm").config.integrations.wrfm.at = nil` directly or restart Neovim. |
| `wrfm.setup: integrations.wrfm.<key> was removed; ...` or `wrfm.attach: <key> was removed; ...` | Replace `only_render_at_cursor` with `at = "cursor"`, and `cursor_mode` with `at = "cursor", mode = "popup"`; see the upgrade section above. |
| `wrfm CLI: not on PATH` in `:WrfmReport` or a health warning | Only `just golden` and the opt-in `WRFM_ORACLE_MODELS` live test need the `wrfm` CLI; the plugin runtime does not invoke it. Install the CLI only for regenerating golden fixtures or running that live comparison. |
| `:WrfmReport` shows `at=unset` or `truncated=true` | `at=unset` means no inline placement is configured, so nothing is drawn for that model; `truncated=true` means the model's footprint exceeds its canvas and `overflow = "clip"` crops it. |

Exact messages and field validation live in [PROTOCOL.md]; user-visible behavior lives in [SPEC.md].

[SPEC.md]: SPEC.md
[PROTOCOL.md]: PROTOCOL.md
[DESIGN.md]: DESIGN.md
[CHANGELOG.md]: CHANGELOG.md
[health.lua]: ../lua/wrfm/health.lua
[report.lua]: ../lua/wrfm/report.lua
[init.lua]: ../lua/wrfm/init.lua
[Justfile]: ../Justfile
[plugin/wrfm.lua]: ../plugin/wrfm.lua
[ftdetect/wrfm.lua]: ../ftdetect/wrfm.lua
[lua/wrfm/init.lua]: ../lua/wrfm/init.lua
[tests/run.lua]: ../tests/run.lua
[test.yaml]: ../.github/workflows/test.yaml
[lint.yaml]: ../.github/workflows/lint.yaml
[.stylua.toml]: ../.stylua.toml
