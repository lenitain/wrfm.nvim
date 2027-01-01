# wrfm.nvim specification

This document owns the user-visible behavior of `wrfm.nvim`: what each operation renders, which state it changes, and how configuration changes results. Field types, defaults, and validation rules live in [PROTOCOL.md]; internal mechanisms and design decisions live in [DESIGN.md]; installation and troubleshooting live in [INSTALL.md].

## Terms

A **model** is one loaded `.wrfm` source file plus its view state (orientation, field of view, distance, spin, watch, and canvas) and registry identity. `wrfm.from_file()` creates a registered model; `wrfm.attach()` creates a model bound as an inline preview.

A **view** is the visual representation of a model. Four view forms exist: a floating window over the editor or an anchor window, a caller-owned buffer painted in place (deprecated), an inline overlay composited into a host buffer's text cells, and a cursor-anchored popup window.

An **inline preview** is a model attached to a host buffer. Its **placement** is either `"cursor"`, which anchors the canvas' top-left cell to the cursor line at column 0, or a table `{ line = <int>, col = <int> }` pinning that cell to a 0-based buffer line and visual column. A nil placement means no inline preview is drawn.

The **canvas** is the `width` × `height` rectangle in braille character cells; each cell carries a 2 × 4 dot grid. A **viewer float** opens non-focusable, so keys stay in the focused window and the float closes through `:WrfmClear` or `model:clear()`.

The **registry** is the in-process list returned by `wrfm.get_models()`. Models carry an `id` (`"model-N"` by default, or an explicit `id`) and an optional `namespace` tag. `wrfm.current` points at the most recently created or reused model, or nil.

**Rendering enabled** is the global switch toggled by `wrfm.enable()` and `wrfm.disable()`. `wrfm.is_enabled()` reads it, and `model:render()` returns `false` while it is off.

Field definitions: [PROTOCOL.md]; module ownership: [DESIGN.md].

## Viewing models

`:Wrfm [file]` renders `file` (expanded and normalized) in a floating viewer; without an argument it renders the current buffer's file and raises `wrfm: no file argument and current buffer is unnamed` when the buffer has no name. The command reuses id `file:<path>`, so running `:Wrfm` twice for the same path re-renders one viewer instead of stacking two. `wrfm.from_file(path, options)` is the Lua entry point; it reads and parses the file immediately, assigns a registry id, sets `wrfm.current`, and raises `wrfm: cannot read '<path>': <reason>` or a `wrfm:<line>: ...` parse error before creating a model.

A viewer float is centered over its anchor window when `window` names a valid window, otherwise over the editor grid with `cmdheight` excluded from the row calculation; `x` and `y` offset the centered position and clamp at 0. The float has `style = "minimal"`, a rounded border, and a centered filename title by default. `border = false` opens a frameless window whose `NormalFloat` and `FloatBorder` highlight groups merge into `Normal`, leaving only the braille art visible. The float is non-focusable and opened without entering it.

`width` and `height` request the canvas in braille cells. Explicit dimensions are honored up to the terminal bounds (`columns - 2` columns and `lines - cmdheight - 2` rows, at least 1). Derived dimensions use the base window (anchor window, the window focused at construction, or the current window), the configured width and height percentages (defaults 80 and 60), the configured `default_width` and `default_height` when set, absolute caps `max_width` and `max_height`, and per-model percentage overrides. `ignore_max_size = true` lifts the percentage and absolute caps for derived dimensions; explicit `width`/`height` options bypass both cap families entirely and only clamp against terminal bounds. [PROTOCOL.md] lists every key and default.

`model:render({ width = w, height = h, x = dx, y = dy })` updates the stored explicit dimensions and/or float offsets and repaints in place; a partial table changes only the named fields. `model:move(x, y)` repositions a float to absolute editor-relative coordinates. A moved float keeps its position across `VimResized` relayout while its size follows layout changes; `render({ x = ..., y = ... })` replaces the manual position with new centered offsets, and hiding then re-rendering a float drops the manual position. `render({...})` on an inline or bound model updates canvas dimensions but opens no float.

A model renders into a bound buffer when created with `from_file({ buffer = bufnr })`. This mode writes braille lines directly into the buffer, stores a snapshot of its original lines and `modifiable` value, and restores them on `hide()`, `clear()`, and `wrfm.disable()`. `from_file({ buffer = ... })` emits a warning once recommending the non-destructive `wrfm.attach(bufnr)` inline preview. Rendering into a deleted buffer raises `wrfm: bound buffer is not valid`.

Calling `render()` before Neovim finishes startup (`vim.v.vim_did_enter == 0`) queues the render on `VimEnter` and returns `false`, so derived sizes use known terminal dimensions. Rendering while the command-line window is open returns `false` and skips the draw. A disabled global switch makes `render()` return `false` without opening windows or painting.

Implementation: [init.lua], [model.lua], [window.lua].

## Inline preview

An inline preview exists only when rendering is enabled and a placement is specified; either one alone paints nothing. `wrfm.attach(bufnr, opts)` resolves the placement from `opts.at`, falling back to `integrations.wrfm.at` from the merged configuration, and raises `wrfm.attach: no position given; pass at = "cursor" or at = { line = <int>, col = <int> } (or set integrations.wrfm.at)` when both are unset. `:WrfmHere` is the command form for the current buffer at the cursor; it raises `wrfm: current buffer has no file name` for an unnamed buffer. `attach()` uses `opts.path` or the buffer name as the model source; an unnamed buffer without `opts.path` raises `wrfm.attach: buffer has no file name; pass opts.path`. Attaching to a buffer that already has an inline preview re-renders the existing model and ignores the rest of the new options; `wrfm.detach(bufnr)` and `:WrfmDetach` clear every inline preview attached to the buffer.

`at = "cursor"` makes the preview follow the cursor line on `CursorMoved` and `CursorMovedI`; the overlay moves to column 0 of the cursor line, and a popup reopens at the current cursor. A fixed `{ line, col }` placement does not follow cursor moves; `line` is a 0-based buffer line and `col` is a 0-based visual column, defaulting to 0. Placement and mode are validated before a model is created; malformed tables, negative or fractional integers, unknown mode strings, and fixed placements with `mode = "popup"` raise instead of being coerced. [PROTOCOL.md] lists the exact messages.

`mode = "overlay"` (the default) paints the wireframe into the buffer's existing cells with `virt_text` overlay extmarks using the `WrfmPreview` highlight group; the buffer's text is left untouched and scrolls with it. Overlay segments land only on buffer cells that exist: rows outside the buffer are dropped, and a segment cannot start inside a double-width glyph or a tab's interior, though an open segment continues across those columns. Cells holding visible glyphs are skipped when `z_order = "text"`; spaces and tab interiors are free cells. Tab expansion uses the buffer's `tabstop`; wide characters occupy all their display columns. `listchars`-rendered whitespace is not treated as occupied, so a model may cover it. With `overflow = "clip"` (the default) the artwork is cropped to the canvas; `overflow = "visible"` expands the painted grid to the model's true footprint, skipping cells with no buffer row or column to land on. When the resulting overlay would exceed 512 extmark segments, the plugin warns once and paints the clipped canvas render for that frame.

`mode = "popup"` requires `at = "cursor"` and opens a floating window with a single border below the cursor; the popup width is the canvas width capped at half the editor width, and its height is the canvas height. The popup is non-focusable and stays open until cleared or hidden; cursor movement reopens it at the new cursor, and spin repaints its buffer in place. The popup buffer is a scratch buffer with `buftype = "nofile"` and `bufhidden = "wipe"`.

The `integrations.wrfm` FileType hook is opt-in (`enabled = false` by default) and unplaced (`at = nil` by default). Enabling it registers a `FileType` autocmd for the configured `filetypes` (default `{ "wrfm" }`); the hook skips unnamed buffers, attaches nothing while `at` is unset and warns once `wrfm: integrations.wrfm.enabled is on but integrations.wrfm.at is unset; nothing is attached. Set at = "cursor" or at = { line = <int>, col = <int> }.`, and otherwise calls `wrfm.attach(bufnr, { path = <buffer name>, at = cfg.at, mode = cfg.mode })` with failures reported through `vim.notify_once`. `clear_in_insert_mode` registers InsertEnter and InsertLeave handlers that clear and repaint inline previews for the integration's `filetypes`; [PROTOCOL.md] records how those values are used as autocmd patterns by the insert events.

`setup()` merges options into `wrfm.config`; unknown top-level keys, unknown integration keys, unknown integration names, and the removed `only_render_at_cursor` and `cursor_mode` keys raise. Validated fields are checked before the affected config value changes: `highlight` resolves to a hex color or group name, `default_overflow` and `default_z_order` must be known enum values, and `default_fov` must lie from 0.1 to 179.9 degrees. Because Lua omits nil values from tables, `setup({ integrations = { wrfm = { at = nil } } })` cannot clear a previously set placement; assign `require("wrfm").config.integrations.wrfm.at = nil` directly or restart Neovim to return to the unplaced state.

Implementation: [init.lua], [inline.lua], [virtcol.lua].

## Hot reload

With `watch = true` (the default), each rendered model watches its source file. The disk channel watches the source file's parent directory so editors that replace files by rename are observed, and falls back to polling the file every 2 seconds when filesystem events are unavailable; if neither mechanism works, the model stays a static snapshot. Edits debounce for 150 ms, then the file is re-read; unchanged mtime/size or text identical to the last parsed content does not repaint. A successful parse swaps geometry while keeping orientation, field of view, pinned distance, spin settings, id, namespace, and watch state. A file that temporarily fails to parse keeps the last good frame and emits one warning until the content becomes valid again; a deleted file keeps the last frame, emits one warning, and stops the watcher. `watch = false` disables both disk and buffer watching.

Inline previews also watch the host buffer's unsaved edits through `nvim_buf_attach`; edits use the same debounce and keep the last good frame on parse failure. Disk and buffer channels share the last parsed text key (trailing whitespace ignored), so saving content that is already displayed does not repaint. Hot reload continues while a model is hidden or rendering is disabled, so `wrfm.enable()` presents the reloaded geometry; `hide()` keeps watchers alive, while `clear()` and `wrfm.clear()` stop and close all timers and watchers.

Implementation: [watcher.lua], [parser.lua].

## Animation and camera

A model starts auto-spinning after `render()` when `auto_spin` is true (the default); each tick rotates around the model's local Y axis by `spin_speed` radians and repaints the current view. The timer interval is `max(1, floor(1000 / max(fps, 1)))` milliseconds; `fps` defaults to 60 and `spin_speed` to 0.02. `pause_spin_when_unfocused = true` (the default) keeps the timer running but skips yaw updates and repaints while the host window is not the focused window for floats and bound models, or while the buffer is not shown in the current window for inline models; refocusing resumes on the next tick. Editor focus loss (`FocusLost`) and suspend (`VimSuspend`) stop active timers and mark them for resumption on `FocusGained` and `VimResume`; a manually stopped spin (`set_spin(false)`) is never restarted by focus events. Spin ticks and rendering are skipped while the command-line window is open.

`model:set_spin(enabled?)` toggles or sets spin, starting the timer when enabled and the model is alive or stopping an existing timer when disabled. `model:set_pitch(degrees)` rotates around the world X axis by the delta from the current pitch, stores the normalized angle in radians, and repaints when alive. `model:set_distance(distance?)` pins camera distance or restores auto-fit with nil and repaints. `model:set_fov(degrees)` validates 0.1–179.9, sets the field of view, and repaints. With no pinned distance, auto-fit frames the model's geometric-mean bounding-box extent at the current field of view; `distance` and `fov` are independent knobs. For inline overlays (not popups), the field of view frames the editor's text area (screen height minus command line and global statusline) while the canvas decides what is cropped, so resizing a split reveals or crops the art without rescaling it; floats, bound buffers, and popups frame the canvas itself.

Implementation: [model.lua], [renderer.lua].

## Model management

`wrfm.from_file` assigns the next default id `model-N` when `options.id` is absent; passing an `id` that is already live returns the existing model and sets `wrfm.current`, ignoring all other options in that call. Clearing an id frees it for reuse. `wrfm.get_models(opts)` returns a new array filtered by `window` (the float window), `buffer` (the bound or inline host buffer), and `namespace` (the model's tag), combining filters conjunctively; unknown filter keys are ignored. `wrfm.clear(id?)` destroys every model matching `id` or all models without an argument; `model:clear()` destroys one model and removes it from the registry.

`wrfm.hide(id?)` closes the view, stops the spin timer, clears inline extmarks and popups, and restores a bound buffer while keeping the model registered, its watchers alive, and its camera, spin, and watch state intact; `wrfm.show(id?)` re-renders matching models, and `model:hide()` / `model:show()` are the single-model forms. `wrfm.disable()` hides all models and switches rendering off, keeping the registry so `wrfm.enable()` repaints every model including those created while disabled; `from_file()` remains legal while disabled. `wrfm.set_highlight(value)` validates the value, stores it as the explicit highlight, and updates `WrfmPreview` in place so live views recolor without a re-render.

Implementation: [init.lua], [model.lua].

## Highlight and appearance

All render paths (float, bound, inline overlay, popup) reference the `WrfmPreview` highlight group by name. `highlight` defaults to `"Yellow"`; a value matching `#RRGGBB` sets a literal foreground color, and any other string links `WrfmPreview` to that highlight group so the color follows the active colorscheme. The default unconfigured value applies with `default = true`, letting a colorscheme that defines `WrfmPreview` itself win; a value supplied through `setup()` or `set_highlight()` forces the definition. The plugin re-applies the configured value on `ColorScheme` events, and malformed values (non-string, or `#` followed by anything other than six hex digits) raise without changing the config. Live views recolor immediately because highlight lookup happens at draw time.

Implementation: [highlight.lua], [plugin/wrfm.lua].

## Commands

| Command | Effect |
| --- | --- |
| `:Wrfm [file]` | Render `file`, or the current buffer's file when no argument is given, in a floating viewer. A second call for the same path reuses the viewer id `file:<path>`. Raises when no argument is given and the current buffer is unnamed. |
| `:WrfmClear [id]` | Destroy the model with id `id` (every match), or all models when `id` is omitted. Unknown ids are a no-op. |
| `:WrfmList` | Echo one tab-separated line per live model: id, mode (`inline`, `float`, or `bound`), `at=`, `spin=`, and source path. With no models it echoes `wrfm: no live models`. |
| `:WrfmHere` | Attach an inline preview to the current buffer with `at = "cursor"`. Repeated calls re-render the existing preview. Raises `wrfm: current buffer has no file name` for an unnamed buffer. |
| `:WrfmDetach` | Clear every inline preview attached to the current buffer. |
| `:WrfmReport` | Open a centered diagnostic floating window containing Neovim and platform info, the merged configuration, a snapshot of every live model, resource counts, and `wrfm` CLI availability. |

`:WrfmReport` opens a buffer with `buftype = "nofile"`, `bufhidden = "wipe"`, and `modifiable = false`, sized to `min(100, columns - 4)` columns and `min(#report_lines + 2, editor lines - 4)` rows. `:WrfmReport` shows the fields and formats in [PROTOCOL.md]. `:checkhealth wrfm` runs Neovim version, render, parser, and timer smoke checks, prints the current configuration, and warns when the optional `wrfm` CLI is absent.

Implementation: [plugin/wrfm.lua], [report.lua], [health.lua].

## Failure behavior

| Situation | Observed result |
| --- | --- |
| Source file cannot be read or parsed | `from_file()` and `:Wrfm` raise before a model is created or registered. Read failures use `wrfm: cannot read '<path>': <reason>`; parse failures use `wrfm:<line>: ...` or `wrfm: ...`. |
| Unknown or removed configuration keys, invalid highlight/overflow/z-order/fov, invalid placement or mode | `setup()` or `attach()` raises before applying the affected value; [PROTOCOL.md] lists every message. |
| `attach()` has no placement | Raises `wrfm.attach: no position given; ...`; nothing is registered. |
| An inline model has no placement when rendered | Warns once (`at unset` message) and paints nothing; `render()` still returns `true`. |
| Overlay exceeds 512 segments | Warns once and paints the clipped canvas render for that frame. |
| Unsaved buffer edit or disk reload fails to parse | Keeps the last good frame and notifies once until the content becomes valid again. |
| Source file disappears during watch | Keeps the last frame, notifies once, and stops the watcher. |
| Filesystem events and polling both unavailable | The model remains a static snapshot; no watcher starts. |
| Bound buffer deleted | The next `render()` raises `wrfm: bound buffer is not valid`; the stale sweep clears the model after `TabEnter`, `BufEnter`, or `WinClosed`. |
| Float closed, anchor window switches buffer, or host buffer deleted | The model is torn down by the stale sweep on `TabEnter`, `BufEnter`, or `WinClosed`; spinning models also tear down on the next tick when their view is no longer alive. |
| Global rendering disabled | `render()` returns `false`; `hide()` closes views; `from_file()` still creates models; `enable()` re-renders the registry. |
| Render called before UI startup or while the command-line window is open | Queues on `VimEnter` and returns `false`, or skips the frame and returns `false`. |
| `wrfm` CLI absent | `:checkhealth wrfm` warns and `:WrfmReport` notes it; the plugin runtime works without the CLI, while `just golden` and the opt-in live oracle test use it. |

Implementation: [init.lua], [model.lua], [inline.lua], [watcher.lua].

## Limits worth knowing

Braille output is limited to a 2 × 4 dot grid per character cell and paints monochrome art through one highlight group (`WrfmPreview`); the plugin does not use image protocols. Inline overlays cannot paint outside existing buffer rows or columns, cannot start a segment inside a double-width glyph or a tab interior, and do not treat `listchars`-rendered whitespace as occupied. A buffer holds at most one inline preview through `attach()` / `:WrfmHere`, and a popup is capped at half the editor width. All registry, view, and watcher state is in-process and disappears when Neovim exits; there is no daemon, persistence layer, or `.wrfm` editing support. CI exercises Neovim `stable` and `nightly` on Ubuntu.

See [DESIGN.md] for implementation gaps and [PROTOCOL.md] for bounds.

[PROTOCOL.md]: PROTOCOL.md
[DESIGN.md]: DESIGN.md
[INSTALL.md]: INSTALL.md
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
[virtcol.lua]: ../lua/wrfm/utils/virtcol.lua
[window.lua]: ../lua/wrfm/utils/window.lua
