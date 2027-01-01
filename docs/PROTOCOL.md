# wrfm.nvim interface reference

This document owns the current-state field reference for every interface `wrfm.nvim` exposes: the `.wrfm` file grammar, `setup()` configuration fields, integration fields, model options, the Lua module and model API, user commands, the `WrfmPreview` highlight group, diagnostic output formats, user-visible messages, and fixed bounds. `wrfm.nvim` has no daemon, socket, or network protocol; all interfaces are Neovim buffers, windows, Lua functions, commands, and the `.wrfm` text format. User-facing behavior lives in [SPEC.md]; mechanism and rationale live in [DESIGN.md].

## `.wrfm` model grammar

A `.wrfm` file is a text document parsed by `lua/wrfm/parser.lua`. Whitespace separates tokens; `#` starts a comment that runs to the end of the line; multiple elements may share one physical line. Parsing starts in the magic stage with `wrfm 1` on one line, continues in the counts stage until both `vertices <N>` and `edges <M>` have been declared, and then accepts body statements in any order.

| Token | Fields | Constraint |
| --- | --- | --- |
| `wrfm` | `1` | Must be the first two tokens of the file on the same line. |
| `vertices` | `<N>` | Non-negative integer; must appear with `edges` before any body element. |
| `edges` | `<M>` | Non-negative integer; must appear with `vertices` before any body element. |
| `v` | `<x> <y> <z>` | Three finite numbers; `nan`, `inf`, `-inf`, and non-numbers are rejected. |
| `e` | `<i> <j>` | Two non-negative integer vertex indices; each index must be less than the number of parsed vertices. |
| `group` | `[name]` | Records a group marker with a 1-based physical line; adds no geometry. A name equal to `v`, `e`, or `group`, or a missing name, is recorded as `(unnamed)` and the next token is parsed normally. |

`group` sections are markers inside the single global vertex list: vertices listed after a group marker keep their global file order and are addressed by the same zero-based indices. The parsed result is `{ vertices = { { x, y, z }, ... }, edges = { { i, j }, ... }, groups = { { name, start_line }, ... } }`. After parsing, the declared vertex and edge counts must equal the parsed counts. Edge validation errors report the zero-based edge number, not a line number.

Implementation: [parser.lua].

## Configuration fields

`wrfm.setup(options)` merges top-level fields into `wrfm.config`, a live table readable at any time. `setup()` raises on an unknown top-level key, an unknown key under `integrations.wrfm`, or an integration name other than `wrfm`. The removed keys `integrations.wrfm.only_render_at_cursor` and `integrations.wrfm.cursor_mode` raise naming their replacement. `setup()` validates `highlight`, `default_overflow`, `default_z_order`, `default_fov`, and the merged `integrations.wrfm` placement/mode before applying the tested value; other fields are assigned without type checks. `setup()` returns nil.

| Key | Type | Default | Field contract |
| --- | --- | --- | --- |
| `default_width` | `integer?` | `nil` | Preferred derived canvas width in columns before the percentage and absolute caps. `nil` makes the derived width equal `floor(base_window_width * max_width_window_percentage / 100)`. |
| `default_height` | `integer?` | `nil` | Preferred derived canvas height in rows before the percentage and absolute caps. `nil` makes the derived height equal `floor(base_window_height * max_height_window_percentage / 100)`. |
| `max_width` | `integer?` | `nil` | Absolute cap in columns for derived widths; `nil` means unlimited. |
| `max_height` | `integer?` | `nil` | Absolute cap in rows for derived heights; `nil` means unlimited. |
| `max_width_window_percentage` | `integer` | `80` | Percentage of the base window width used to derive and cap widths; overridden per model by `max_width_window_percentage`. |
| `max_height_window_percentage` | `integer` | `60` | Percentage of the base window height used to derive and cap heights; overridden per model by `max_height_window_percentage`. |
| `default_overflow` | `"clip"` or `"visible"` | `"clip"` | Default inline overflow. Validated by `Model.check_enum` in `setup()`. |
| `default_z_order` | `"model"` or `"text"` | `"model"` | Default inline compositing order. Validated by `Model.check_enum` in `setup()`. |
| `default_pitch` | `number` | `23` | Initial pitch in degrees. |
| `default_fov` | `number` | `60` | Field of view in degrees; validated from 0.1 to 179.9. |
| `default_distance` | `number?` | `nil` | Camera distance when a model does not set `distance`; `nil` means auto-fit. |
| `default_auto_spin` | `boolean` | `true` | Whether a rendered model starts spinning. |
| `default_spin_speed` | `number` | `0.02` | Radians added to the local spin per timer tick. |
| `default_watch` | `boolean` | `true` | Whether a model starts disk and buffer watchers. |
| `highlight` | `string` | `"Yellow"` | Wireframe color: `#RRGGBB` sets a literal foreground; any other string links `WrfmPreview` to that theme group. Validated in `setup()` when provided. |
| `pause_spin_when_unfocused` | `boolean` | `true` | Skip spin updates and repaints while the model's host window or buffer is not focused. |
| `fps` | `number` | `60` | Timer frequency; the interval is `max(1, floor(1000 / max(fps, 1)))` ms. |
| `integrations` | `table` | `{ wrfm = { ... } }` | Integration configuration; only the `wrfm` sub-table is accepted. |

Because Lua omits nil entries from option tables, `setup({ integrations = { wrfm = { at = nil } } })` leaves an existing `at` unchanged. Set `require("wrfm").config.integrations.wrfm.at = nil` directly to return to the unplaced state.

Implementation: [init.lua].

## Integration fields

| Key | Type | Default | Field contract |
| --- | --- | --- | --- |
| `integrations.wrfm.enabled` | `boolean` | `false` | Registers the FileType auto-attach hook while true. Each `setup()` call with an `integrations` table rebuilds the hook group; setting it false deletes the `wrfm.integrations` augroup. |
| `integrations.wrfm.at` | placement or `nil` | `nil` | Auto-attach placement: `"cursor"` or `{ line = <int>, col = <int> }`. When `nil`, the hook attaches nothing and warns once. |
| `integrations.wrfm.mode` | `"overlay"` or `"popup"` | `"overlay"` | Auto-attach rendering channel; validated together with `at`; `"popup"` requires `at = "cursor"`. |
| `integrations.wrfm.clear_in_insert_mode` | `boolean` | `false` | Registers `InsertEnter` and `InsertLeave` autocmds with `filetypes` as their patterns; `InsertEnter` clears inline extmarks and closes popups for matching models, `InsertLeave` re-renders inline models. |
| `integrations.wrfm.filetypes` | `string[]` | `{ "wrfm" }` | Autocmd patterns for the FileType auto-attach hook and for the insert-mode handlers. |

**Insert-mode pattern note.** `InsertEnter` and `InsertLeave` autocmd patterns match buffer file names, while `FileType` patterns match filetype names. With the default `filetypes = { "wrfm" }`, the insert handlers do not match buffers named `*.wrfm`; they fire only when a `filetypes` entry is also a filename pattern such as `*.wrfm`, which in turn stops the FileType hook from matching buffers with filetype `wrfm`. This is the behavior of the current implementation.

### Removed configuration keys

| Removed key | Replacement | Error text |
| --- | --- | --- |
| `integrations.wrfm.only_render_at_cursor` | `at = "cursor"` | `wrfm.setup: integrations.wrfm.only_render_at_cursor was removed; use at = "cursor" instead` |
| `integrations.wrfm.cursor_mode` | `at = "cursor", mode = "popup"` | `wrfm.setup: integrations.wrfm.cursor_mode was removed; use at = "cursor" with mode = "popup" instead` |
| `attach(..., { only_render_at_cursor = ... })` | `at = "cursor"` | `wrfm.attach: only_render_at_cursor was removed; use at = "cursor"` |
| `attach(..., { cursor_mode = ... })` | `at = "cursor", mode = "popup"` | `wrfm.attach: cursor_mode was removed; use at = "cursor" with mode = "popup"` |

Implementation: [init.lua], [plugin/wrfm.lua].

## Model options

`wrfm.from_file(path, options)` and `wrfm.attach(bufnr, opts)` accept the following fields. `attach()` additionally accepts `path` (the source file; defaults to the buffer name). Unknown model option keys are ignored by `Model.from_file`.

| Option | Type | Default | Field contract |
| --- | --- | --- | --- |
| `window` | `integer?` | `nil` | Anchor the floating viewer to this window (`relative = "win"`). The window's buffer at creation is remembered for stale-context checks. |
| `buffer` | `integer?` | `nil` | Paint into this caller-owned buffer instead of opening a float. Deprecated; emits a warning once and recommends `wrfm.attach(bufnr)`. |
| `width` | `integer?` | `nil` | Explicit canvas width in braille cells; clamped only by terminal bounds (`columns - 2`). |
| `height` | `integer?` | `nil` | Explicit canvas height in braille cells; clamped only by terminal bounds (`lines - cmdheight - 2`). |
| `x` | `integer?` | `nil` | Horizontal offset from the centered float placement; clamped at column 0. Ignored by inline and bound views. |
| `y` | `integer?` | `nil` | Vertical offset from the centered float placement; clamped at row 0. Ignored by inline and bound views. |
| `max_width_window_percentage` | `integer?` | `nil` | Per-model width percentage cap overriding the config value for derived sizes. |
| `max_height_window_percentage` | `integer?` | `nil` | Per-model height percentage cap overriding the config value for derived sizes. |
| `ignore_max_size` | `boolean` | `false` | Lift percentage and absolute caps for derived sizes. Explicit `width`/`height` already bypass those caps. |
| `namespace` | `string?` | `nil` | Registry tag matched by `wrfm.get_models({ namespace = ... })`. |
| `distance` | `number?` | `default_distance` (`nil`) | Pin camera distance; `nil` restores auto-fit. |
| `fov` | `number` | `default_fov` (`60`) | Field of view in degrees; validated from 0.1 to 179.9. |
| `pitch` | `number` | `default_pitch` (`23`) | Initial pitch in degrees; converted to radians and composed with `yaw`. |
| `yaw` | `number` | `0` | Initial yaw in degrees; converted to radians. |
| `auto_spin` | `boolean` | `default_auto_spin` (`true`) | Start the spin timer after `render()`. |
| `spin_speed` | `number` | `default_spin_speed` (`0.02`) | Local Y rotation in radians per tick. |
| `pause_spin_when_unfocused` | `boolean` | `pause_spin_when_unfocused` (`true`) | Skip spin updates while the host window or buffer is not focused. |
| `watch` | `boolean` | `default_watch` (`true`) | Start disk and buffer watchers after `render()`. |
| `border` | `boolean` | `true` | Float border and filename title; `false` opens a frameless float with `NormalFloat`/`FloatBorder` merged into `Normal`. Ignored by inline and bound views. |
| `overflow` | `"clip"` or `"visible"` | `default_overflow` (`"clip"`) | Inline-only overflow behavior; validated by `Model.check_enum`. Floats and bound buffers always clip. |
| `z_order` | `"model"` or `"text"` | `default_z_order` (`"model"`) | Inline-only compositing order; validated by `Model.check_enum`. |
| `at` | placement or `nil` | `nil` | Inline placement: `"cursor"` or `{ line = <int>, col = <int> }`. Required for an inline preview; floats ignore it. |
| `mode` | `"overlay"` or `"popup"` | `"overlay"` | Inline channel. `attach()` resolves it from `integrations.wrfm.mode`; `"popup"` requires `at = "cursor"`. |
| `id` | `string?` | `"model-N"` | Registry identity. `from_file()` reuses a live model with the same id and ignores the other options in that call. |

Placement validation, run by `setup()` for `integrations.wrfm` and by `attach()` for a resolved placement: `mode` must be `"overlay"` or `"popup"`; `at` must be `"cursor"`, `{ line = <int>, col = <int> }`, or nil where allowed; `line` is a required non-negative integer; `col`, when present, is a non-negative integer; `mode = "popup"` requires `at = "cursor"` (`at = nil` with popup gets the "needs at" message; a table with popup gets the "anchors at the cursor" message).

Implementation: [model.lua], [init.lua].

## Lua module API

| Function | Signature | Returns | Contract |
| --- | --- | --- | --- |
| `setup` | `setup(options?)` | nil | Validates and merges configuration. Raises on unknown keys, removed keys, invalid `highlight`, invalid `default_overflow`/`default_z_order`, `default_fov` outside 0.1–179.9, or an invalid merged placement/mode. |
| `from_file` | `from_file(path, options?)` | `WrfmModel` | Reads and parses `path`; raises `wrfm: cannot read '%s': %s` or a parser error. Registers the model, assigns `id` (`options.id` or `model-N`), stores `namespace`, sets `wrfm.current`, and returns the model. A live matching `options.id` is returned as-is after setting `wrfm.current`. Does not render. |
| `attach` | `attach(bufnr, opts?)` | `WrfmModel` | Attaches an inline preview to `bufnr`. Re-renders and returns the existing inline model when the buffer already carries one. Resolves `at`/`mode` from `opts` and `integrations.wrfm`, validates them, raises when no placement is available or the buffer has no path and no `opts.path`, then creates the model via `from_file(path, opts)`, marks it inline, binds it to `bufnr`, and calls `render()`. |
| `detach` | `detach(bufnr)` | nil | Clears every inline model whose `inline_bufnr` equals `bufnr`. |
| `get_models` | `get_models(opts?)` | `WrfmModel[]` | Returns a new array filtered conjunctively by `opts.window` (matches `model.winid`), `opts.buffer` (matches `model.bufnr` or `model.inline_bufnr`), and `opts.namespace` (matches `model.namespace`). Unknown keys are ignored. |
| `clear` | `clear(id?)` | nil | With nil, calls `clear()` on every model; with `id`, clears every model whose `id` matches. Unknown ids are a no-op. |
| `hide` | `hide(id?)` | nil | Calls `hide()` on every model, or on models matching `id`. |
| `show` | `show(id?)` | nil | Calls `render()` on every model, or on models matching `id`. |
| `enable` | `enable()` | nil | Sets the global rendering switch true and renders every registered model. |
| `disable` | `disable()` | nil | Sets the global rendering switch false and calls `hide()` on every registered model. |
| `is_enabled` | `is_enabled()` | boolean | Returns the global rendering switch. |
| `set_highlight` | `set_highlight(value)` | nil | Validates and stores `value` as an explicit highlight and applies it to `WrfmPreview`; live views recolor on the next draw. Raises on invalid values. |

| Field | Type | Meaning |
| --- | --- | --- |
| `wrfm.config` | `WrfmConfig` | Live merged configuration table. |
| `wrfm.current` | `WrfmModel?` | Most recently created, reused, or attached model; cleared when that model unregisters. |
| `wrfm.models` | `WrfmModel[]` | Ordered registry array; `get_models()` filters this list. |
| `wrfm.inline_ns` | `integer` | Shared extmark namespace for inline overlay extmarks (`vim.api.nvim_create_namespace("wrfm-inline")`). |
| `wrfm.enabled` | `boolean` | Global rendering switch; read it through `is_enabled()` and change it through `enable()`/`disable()`. |

Implementation: [init.lua].

## Model API

| Method | Signature | Returns | Contract |
| --- | --- | --- | --- |
| `render` | `render(geometry?)` | boolean | When rendering is enabled and neither deferred nor skipped, applies `geometry` (`width`, `height`, `x`, `y`) first, then draws the model and starts spin/watch resources. Returns `false` when deferred to `VimEnter`, when rendering is disabled, or while the command-line window is open; returns `true` after a draw. Raises `wrfm: bound buffer is not valid` when the bound buffer was deleted. |
| `hide` | `hide()` | nil | Stops and closes the spin timer, clears inline extmarks, closes popups and floats, and restores a bound buffer's saved content. Keeps the model registered and disk/buffer watchers running; clears the restore snapshot, `winid`, and focus/suspend pause flags. |
| `show` | `show()` | boolean | Calls `render()` and returns its result. |
| `clear` | `clear()` | nil | Destroys the view: stops and closes the timer, clears inline extmarks, closes popups/floats, restores or deletes buffers as appropriate, stops watchers, and unregisters the model. |
| `move` | `move(x, y)` | nil | Repositions a float to editor-relative column `x` and row `y`, marks the float as manually moved, and preserves size/border/title. No-op when no valid float window exists. |
| `set_spin` | `set_spin(enabled?)` | nil | Toggles spin when `enabled` is nil, otherwise sets it. Starts the timer when enabled and the model is alive; stops the timer when disabled. |
| `set_pitch` | `set_pitch(degrees)` | nil | Pre-multiplies the orientation by the world-X rotation from the current pitch to `degrees`, stores the normalized pitch in radians, and repaints when alive. |
| `set_distance` | `set_distance(distance?)` | nil | Pins camera distance or restores auto-fit with nil, and repaints when alive. |
| `set_fov` | `set_fov(degrees)` | nil | Validates 0.1–179.9, sets the field of view, and repaints when alive. |
| `footprint` | `footprint()` | `occupied, min_col, max_col, min_row, max_row` | Returns the unclipped cell bounding box of the current view (`occupied = false` means nothing is visible and the bounds are placeholders). |
| `overflows` | `overflows()` | boolean | Returns true when the footprint is occupied and extends past the canvas (`min_col < 0`, `max_col > width - 1`, `min_row < 0`, or `max_row > height - 1`). |

| Field | Type | Meaning |
| --- | --- | --- |
| `id`, `path`, `namespace` | `string`, `string`, `string?` | Registry identity, source path, optional namespace tag. |
| `vertices`, `edges` | `WrfmVec3[]`, `WrfmEdge[]` | Parsed geometry: `{ x, y, z }` vertices and zero-based `{ i, j }` edges. Replaced on hot reload. |
| `width`, `height` | `integer?` | Resolved canvas size in braille cells after `_resolve_size()`. |
| `pitch`, `yaw` | `number` | Display angles in radians; `rot` is the authoritative 3×3 model-to-world matrix. |
| `rot` | `number[][]` | Current 3×3 row-major orientation matrix. |
| `fov` | `number` | Field of view in degrees. |
| `dist_opt` | `number?` | Pinned camera distance; nil means auto-fit. |
| `fit_dist` | `number` | Auto-fit camera distance computed for the current geometry and view. |
| `auto_spin`, `spin_speed` | `boolean`, `number` | Spin setting and radians per tick. |
| `pause_spin_when_unfocused` | `boolean` | Whether spin skips frames while the host is unfocused. |
| `watch`, `watch_started` | `boolean`, `boolean?` | Watch setting and whether the disk watcher is active. |
| `border` | `boolean` | Float border/title flag. |
| `overflow`, `z_order` | `"clip"`/`"visible"`, `"model"`/`"text"` | Inline compositing options. |
| `placement`, `mode` | placement or `nil`, `"overlay"`/`"popup"` | Inline placement and channel. |
| `inline`, `inline_bufnr` | `boolean`, `integer?` | Whether the model is an inline preview and its host buffer. |
| `bufnr` | `integer?` | Scratch buffer for floats, host buffer for bound/inline models. |
| `winid` | `integer?` | Floating viewer window. |
| `popup_winid` | `integer?` | Cursor popup window in `mode = "popup"`. |
| `timer` | `uv_timer_t?` | Spin timer handle. |
| `watcher`, `poll` | `uv_fs_event_t?`, `uv_fs_poll_t?` | Disk watcher handle or fallback poller. |
| `inline_extmark_ids` | `integer[]?` | Extmark ids of the current inline overlay frame; nil when cleared. |
| `restore` | `{ modifiable: boolean, lines: string[] }?` | Bound-buffer content snapshot while painted. |
| `inline_ns` | `integer` | Shared extmark namespace used for overlay and popup highlights. |

Fields not listed here are internal scheduling, dedup, and warning flags; read them only for diagnostics.

Implementation: [model.lua].

## User commands

| Command | Arguments | Completion | Contract |
| --- | --- | --- | --- |
| `:Wrfm` | `[file]`, optional | `file` | Uses `vim.fs.normalize(vim.fn.expand(arg))` when an argument is given, otherwise the current buffer name; raises `wrfm: no file argument and current buffer is unnamed` when both are empty. Calls `wrfm.from_file(path, { id = "file:" .. path }):render()`. |
| `:WrfmClear` | `[id]`, optional | none | Calls `wrfm.clear(id)` when an argument is given, otherwise `wrfm.clear()`. |
| `:WrfmList` | none | none | Echoes `wrfm: no live models` when empty, otherwise one line per model formatted `%s\t%s\tat=%s\tspin=%s\t%s` with id, mode (`inline`, `float`, or `bound`), placement (`cursor`, `L,C`, or `-`), `tostring(auto_spin)`, and source path. |
| `:WrfmHere` | none | none | Raises `wrfm: current buffer has no file name` for an unnamed buffer; otherwise calls `wrfm.attach(bufnr, { path = buffer_name, at = "cursor" })`. |
| `:WrfmDetach` | none | none | Calls `wrfm.detach(current_buf)`. |
| `:WrfmReport` | none | none | Opens a diagnostic floating window showing `require("wrfm.report").generate()` output. |

`:WrfmReport` opens a `buftype = "nofile"`, `bufhidden = "wipe"`, `modifiable = false` buffer in a non-entered float with `style = "minimal"`, rounded border, centered title ` wrfm report `, width `min(100, columns - 4)`, height `min(#report_lines + 2, editor lines - 4)`, and centered row/column.

Implementation: [plugin/wrfm.lua].

## Highlight group

`WrfmPreview` is the single highlight group used by every render path. `wrfm.highlight.resolve(value)` accepts a string: a value matching `^#[%x][%x][%x][%x][%x][%x]$` becomes `{ fg = value }`; any other string becomes `{ link = value }`. Non-strings raise `wrfm: highlight must be a string (hex color or group name), got <type>`; strings beginning with `#` that fail the six-digit hex pattern raise `wrfm: invalid hex color '<value>' (expected #RRGGBB)`.

`apply(value, opts)` sets `WrfmPreview` through `vim.api.nvim_set_hl(0, "WrfmPreview", definition)`. When `opts.force` is false (the unconfigured default), the definition sets `default = true`, so a colorscheme's own `WrfmPreview` definition takes precedence. Values supplied through `wrfm.setup({ highlight = ... })` or `wrfm.set_highlight()` set `force = true`. `plugin/wrfm.lua` applies the configured value at load time and re-applies it on every `ColorScheme` autocmd.

Implementation: [highlight.lua], [plugin/wrfm.lua].

## Diagnostics formats

`:WrfmList` line format is `%s\t%s\tat=%s\tspin=%s\t%s`; placement labels are `-` (unset), `cursor`, or `%d,%d` (`line,col`).

`:WrfmReport` output lines, produced by `require("wrfm.report").generate()`:

- Header: `neovim: %d.%d.%d` and `platform: %s %s (%s)` (or `platform: unknown`).
- Config: `config: fps=%s default_pitch=%s default_fov=%s default_distance=%s default_auto_spin=%s default_spin_speed=%s default_watch=%s`; `config: default_size=%sx%s integrations.wrfm.enabled=%s at=%s mode=%s clear_in_insert_mode=%s`; `config: default_overflow=%s default_z_order=%s`; `config: max_width=%s max_height=%s max_width_window_percentage=%s%% max_height_window_percentage=%s%%`.
- Models: `models: none live`, or `models: %d live` followed by one line per model: `  %s [%s] %s %sx%s ref=%sd fov=%s overflow=%s truncated=%s z_order=%s channel=%s at=%s pitch=%s yaw=%s dist=%s spin=%s speed=%.3f watch=%s buf=%s win=%s | %s`.
- Model line fields: id, mode (`inline`, `float`, or `bound`), namespace or `-`, canvas `width`×`height`, `ref` dot height, `fov`, `overflow`, `overflows()` result, `z_order`, inline channel (`overlay`, `popup`, or `-`), placement (`unset`, `cursor`, or `L,C`), pitch/yaw degrees (`%.0f`), distance (`%.2f` when pinned or `auto %.2f`), active timer boolean, `spin_speed`, `watch_started == true`, buffer id, window id, source path.
- Resources: `resources: active spin timers=%d file watchers=%d` and `wrfm CLI: found` or ``wrfm CLI: not on PATH (only needed for `just golden`)``.

`:checkhealth wrfm` runs and reports:

- Neovim version floor: ok `Neovim %d.%d.%d`, error `Neovim %d.%d.%d is too old; wrfm needs >= 0.11`.
- Render pipeline: ok `render pipeline: inline cube rasterized to braille`, error `render smoke test failed: <err>`.
- Parser: ok `.wrfm parser: minimal model accepted`, error `parser smoke test failed: <err>`.
- Timer: ok `uv timers available (auto-spin)`, error `timer smoke test failed: <err>`.
- Config info lines covering `fps`, `default_pitch`, `default_fov`, `default_auto_spin`, `default_spin_speed`, `default_watch`, `highlight`; `default_overflow` and `default_z_order`; and `max_width`, `max_height`, `max_width_window_percentage`, `max_height_window_percentage`, plus a `wrfm` CLI advisory: ok ``wrfm CLI found on PATH (golden fixtures can be regenerated with `just golden`)`` or warn `wrfm CLI not on PATH — only needed to regenerate golden fixtures, not to run this plugin`.

Implementation: [report.lua], [health.lua].

## Message catalog

Messages are raised with `error(..., 0)` or shown through `vim.notify_once` at warning level. Format placeholders follow Lua's `string.format`; `<...>` denotes concatenated runtime text where no format specifier is used.

| Message template | Raised when |
| --- | --- |
| `wrfm.setup: unknown option '%s'` | `setup()` receives an unknown top-level key. |
| `wrfm.setup: unknown integration option '%s'` | `setup()` receives an unknown key under `integrations.wrfm`. |
| `wrfm.setup: unknown integration '%s'` | `setup()` receives an `integrations` key other than `wrfm`. |
| `wrfm.setup: integrations.wrfm.%s was removed; %s` | Removed integration key; the second placeholder is `use at = "cursor" instead` or `use at = "cursor" with mode = "popup" instead`. |
| `%s: mode must be "overlay" or "popup", got %s` | Invalid `mode` in `setup()` (`where = "wrfm.setup: integrations.wrfm"`) or `attach()` (`where = "wrfm.attach"`). |
| `%s: mode = "popup" needs at = "cursor"` | `mode = "popup"` with `at = nil` in the same placement check. |
| `%s: at must be "cursor" or { line = <int>, col = <int> }, got %s` | `at` is neither nil, `"cursor"`, nor a table. |
| `%s: at.line must be a non-negative integer, got %s` | `at.line` is not a non-negative integer. |
| `%s: at.col must be a non-negative integer, got %s` | `at.col` is present and not a non-negative integer. |
| `%s: mode = "popup" anchors at the cursor; use at = "cursor"` | `mode = "popup"` with a table placement. |
| `wrfm: highlight must be a string (hex color or group name), got %s` | `highlight` is not a string. |
| `wrfm: invalid hex color '%s' (expected #RRGGBB)` | `highlight` starts with `#` but does not match six hex digits. |
| `wrfm: %s must be %s, got %s` | Invalid enum: `default_overflow` in `setup()` or `overflow` in model options accepts `"clip"` or `"visible"`; `default_z_order` or `z_order` accepts `"model"` or `"text"`. |
| `wrfm: %s must be a number from %s to %s, got %s` | Out-of-range or non-number field of view (`default_fov` in `setup()`, `fov` in `from_file()`/`set_fov()`); bounds are `0.1` and `179.9`. |
| `wrfm: cannot read '%s': %s` | `from_file()` cannot open the source file. |
| `wrfm: from_file({ buffer = ... }) is deprecated; use wrfm.attach(bufnr) for non-destructive inline preview` | `from_file({ buffer = ... })` warning once. |
| `wrfm: bound buffer is not valid` | `render()` on a bound model whose buffer was deleted. |
| `wrfm.attach: buffer has no file name; pass opts.path` | `attach()` on an unnamed buffer without `opts.path`. |
| `wrfm.attach: %s was removed; use %s` | Removed `only_render_at_cursor` or `cursor_mode` in `attach()`. |
| `wrfm.attach: no position given; pass at = "cursor" or at = { line = <int>, col = <int> } (or set integrations.wrfm.at)` | `attach()` resolves no placement and no popup-specific error applies first. |
| `wrfm: integrations.wrfm.enabled is on but integrations.wrfm.at is unset; nothing is attached. Set at = "cursor" or at = { line = <int>, col = <int> }.` | Auto-attach FileType hook fires with `enabled = true` and `at = nil`; `vim.notify_once` warning. |
| `wrfm: auto-attach failed: <error>` | `attach()` called by the auto-attach hook raises; `vim.notify_once` warning. |
| `wrfm: <id> has no placement (at unset); nothing rendered. Pass at = "cursor" or at = { line = <int>, col = <int> } to attach a preview.` | Inline render reaches `_render_inline()` with no placement; warning once per model. |
| `wrfm: <id> overflow=<overflow> produces <n> overlay segments (>512); clipping to the canvas this frame` | Overlay segment count exceeds 512; warning once per model. |
| `wrfm: buffer edit failed to parse (<error>), keeping last view` | Inline buffer channel parse failure; warning once until recovery. |
| `wrfm: model file disappeared, keeping last view: <path>` | Disk watcher finds the file missing; warning once and watcher stops. |
| `wrfm: cannot reread '<path>': <error>` | Disk watcher cannot open an existing file; warning once, watcher continues. |
| `wrfm: reload of '<path>' failed (<error>), keeping last view` | Disk reload parse failure; warning once until recovery. |
| `wrfm:<line>: invalid <what> '<token>'` | Parser rejects a non-finite or non-numeric count/vertex coordinate (`<what>` is `vertices count`, `edges count`, or `vertex x`/`vertex y`/`vertex z`). |
| `wrfm:<line>: <what> must be a non-negative integer, got '<token>'` | Parser rejects a negative or fractional count or edge index. |
| `wrfm:<line>: expected magic line 'wrfm 1', got '<token>'` | First tokens are not `wrfm 1`. |
| `wrfm:<line>: expected counts 'vertices <N> edges <M>'` | Counts stage sees a token other than `vertices` or `edges`. |
| `wrfm:<line>: 'v' needs exactly three coordinates` | `v` statement has fewer than three coordinates. |
| `wrfm:<line>: 'e' needs exactly two indices` | `e` statement has fewer than two indices. |
| `wrfm:<line>: unexpected element '<token>'` | Unknown body token. |
| `wrfm: empty model file` | File has no magic tokens. |
| `wrfm: missing counts 'vertices <N> edges <M>'` | File ends before both counts are declared. |
| `wrfm: counts mismatch: declared vertices %d edges %d, found %d and %d` | Declared counts differ from parsed counts. |
| `wrfm: edge %d references out-of-range vertex %d` | Edge index is `>=` parsed vertex count; first number is the zero-based edge index. |
| `wrfm: no file argument and current buffer is unnamed` | `:Wrfm` with no argument in an unnamed buffer. |
| `wrfm: no live models` | `:WrfmList` with an empty registry. |
| `wrfm: current buffer has no file name` | `:WrfmHere` in an unnamed buffer. |

Implementation: [init.lua], [model.lua], [inline.lua], [watcher.lua], [parser.lua], [highlight.lua], [plugin/wrfm.lua].

## Constants and bounds

| Constant | Value | Owner |
| --- | --- | --- |
| Minimum Neovim | `0.11.0` | [health.lua] |
| Default field of view | `60` degrees | [renderer.lua], [init.lua] |
| Field-of-view range | `0.1`–`179.9` degrees | [model.lua] |
| Auto-fit margin | `2` | [renderer.lua] |
| Near plane | `0.1` depth units | [renderer.lua] |
| Empty-model fallback distance | `8` | [renderer.lua] |
| Default pitch / spin speed / fps | `23` degrees / `0.02` radians / `60` | [init.lua] |
| Default size percentages | `80`% width / `60`% height | [init.lua] |
| Terminal canvas bounds | width `columns - 2`, height `lines - cmdheight - 2`, each at least 1 | [model.lua] |
| Reload / buffer debounce | `150` ms | [watcher.lua] |
| Poll fallback interval | `2000` ms | [watcher.lua] |
| Overlay segment cap | `512` extmarks per frame | [inline.lua] |
| Popup width cap | `floor(editor columns / 2)` | [inline.lua] |
| Highlight hex pattern | `^#[%x][%x][%x][%x][%x][%x]$` | [highlight.lua] |

Implementation: [health.lua], [init.lua], [model.lua], [renderer.lua], [watcher.lua], [inline.lua], [highlight.lua].

[SPEC.md]: SPEC.md
[DESIGN.md]: DESIGN.md
[init.lua]: ../lua/wrfm/init.lua
[model.lua]: ../lua/wrfm/model.lua
[inline.lua]: ../lua/wrfm/inline.lua
[watcher.lua]: ../lua/wrfm/watcher.lua
[parser.lua]: ../lua/wrfm/parser.lua
[renderer.lua]: ../lua/wrfm/renderer.lua
[highlight.lua]: ../lua/wrfm/highlight.lua
[report.lua]: ../lua/wrfm/report.lua
[health.lua]: ../lua/wrfm/health.lua
[plugin/wrfm.lua]: ../plugin/wrfm.lua
