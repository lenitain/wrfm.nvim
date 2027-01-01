# wrfm.nvim design

This document owns how `wrfm.nvim` is built: module ownership, the load and render pipeline, view framing, inline compositing, watch channels, model lifecycle, failure mapping, design decisions, and known limits. Field-level contracts live in [PROTOCOL.md]; user-visible behavior lives in [SPEC.md]; installation and operations live in [INSTALL.md].

## Terms

A **model** is a `WrfmModel` table built by `Model.from_file()` and registered by `wrfm.from_file()` or `wrfm.attach()`. The model owns its parsed `vertices` and `edges`, camera state (`rot`, `pitch`, `yaw`, `fov`, `dist_opt`, `fit_dist`), canvas size, spin timer, watchers, and one view channel.

A **view** is the `WrfmView` table returned by `Model:_view()`: `rot`, `dist`, `width`, `height`, `ref_height`, and `fov_deg`. The **canvas** is the `width` × `height` crop box in braille cells (2 × 4 dots per cell). **`ref_height`** is the dot height the field of view subtends; floats, bound buffers, and popups use `height * 4`, while an inline overlay uses `term.text_lines() * 4`. The **viewport** is that `ref_height`; the canvas decides what is cropped, not how large the art is projected.

The **footprint** is the unclipped cell box returned by `renderer.footprint()` for the current view. **Bleed** is the extra left/right/top/bottom cells added around the canvas when `overflow = "visible"`, computed from the footprint so every painted dot survives. An **inline overlay** paints segments of braille text as `virt_text` overlay extmarks in the shared `wrfm.inline_ns` namespace. A **popup** paints the same frame in its own scratch buffer and floating window.

A **host buffer** is the buffer an inline preview decorates; **source path** is the `.wrfm` file a model loads. The **registry** is `wrfm.models`, an ordered array of live models; `wrfm.current` points at the last model created, reused, or attached. **Rendering enabled** is the `wrfm.enabled` boolean switched by `wrfm.enable()` and `wrfm.disable()`.

A **watcher** is the pair of disk and buffer channels owned by a model: a directory `fs_event` watcher or fallback `fs_poll` timer, plus an `nvim_buf_attach` buffer watcher for inline previews. Both channels feed the same `last_text` dedup key.

Field contracts: [PROTOCOL.md]; user behavior: [SPEC.md].

## Module ownership

| Module | Owns | Delegates elsewhere |
| --- | --- | --- |
| [wrfm.lua] | Entry alias returning `require("wrfm.init")`. | — |
| [init.lua] | Configuration defaults and validation, model registry, global switch, `from_file`/`attach`/`detach`, placement validation, integration hook registration, lazy cursor-follow/resize/lifecycle autocmd groups. | Per-model state and drawing to [model.lua]. |
| [model.lua] | Model construction, option resolution, canvas sizing and relayout, float/bound window lifecycle, frame painting, camera setters, spin timer, focus pause, teardown, footprint queries. | Parsing to [parser.lua], rasterization to [renderer.lua], inline rendering to [inline.lua], watching to [watcher.lua]. |
| [inline.lua] | Overlay origin, bleed calculation, segment building, `virt_text` extmark painting, popup window lifecycle, cursor-follow repaint. | Projection and dot grids to [renderer.lua], visual-column scans to [virtcol.lua]. |
| [watcher.lua] | Disk directory watcher and poll fallback, buffer `on_lines` watcher, debounce timers, `last_text` and stat dedup, reload warnings. | Parsing to [parser.lua], repaint scheduling to the model. |
| [parser.lua] | `.wrfm` grammar, comment stripping, finite-number and integer validation, count and edge-index checks, group markers. | — |
| [renderer.lua] | Rotation matrices, local/world rotation helpers, perspective projection, auto-fit extent and distance, Cohen-Sutherland clipping, dot snapping, Bresenham rasterization, footprints, braille cell output. | — |
| [highlight.lua] | `WrfmPreview` resolution from hex color or theme link and application with `force`. | — |
| [report.lua] | Snapshot text lines for `:WrfmReport` and `require("wrfm.report").generate()`. | Model queries and config reads. |
| [health.lua] | `:checkhealth wrfm` smoke tests and config/CLI advisory lines. | Parser and renderer smoke calls. |
| [plugin/wrfm.lua] | User commands, load-time `WrfmPreview` application and `ColorScheme` hook, integration hook arming. | `wrfm` module API. |
| [ftdetect/wrfm.lua] | `.wrfm` extension to `filetype=wrfm` registration. | — |
| [term.lua] | Editor text-line count (`lines - cmdheight - statusline`). | — |
| [window.lua] | Centered float geometry over the editor or an anchor window, offset clamping. | — |
| [virtcol.lua] | Visual-column to byte-column scan, tab expansion, wide-character occupancy. | — |

## Load, registration, and view flow

```text
.wrfm file ──io.open + parser.parse──► vertices + edges
                                          │
Model:_view() ──► rot, dist, width, height, ref_height, fov_deg
                                          │
renderer.project ─► clip edges ─► snap dots ─► Bresenham ─► braille cells
                                          │
        ┌─────────────────────────────────┼──────────────────────────────────┐
 float/bound: render_frame ─► text lines          popup: render_frame ─► popup buffer
 inline overlay: rasterize(bleed) ─► bytes/columns ─► virt_text extmarks
```

`Model.from_file(path, options)` opens the file with `io.open`, reads it as one string, calls `parser.parse(text)`, and builds a `WrfmModel` table with the geometry and view settings. Read failure raises `wrfm: cannot read '<path>': <reason>`; parse failure propagates the parser's message; no model is created. Initial `rot` is `renderer.rotation(pitch, yaw)`, `last_text` is the trailing-whitespace-trimmed source text, and `owns_buffer` is true unless `options.buffer` was supplied.

`wrfm.from_file(path, options)` wraps `Model.from_file()`: it first scans the registry for a live model whose `id` equals `options.id` and returns that model after setting `wrfm.current`; otherwise it increments the default id counter, assigns `options.id` or `model-N`, stores `namespace` and the shared `inline_ns`, sets `wrfm.current`, and calls `M._register(model)`. Registration appends to `wrfm.models` and lazily creates the `wrfm.resize` and `wrfm.lifecycle` autocmd groups. `from_file()` never renders; callers call `model:render()` or use `attach()`.

`wrfm.attach(bufnr, opts)` scans `get_models({ buffer = bufnr })` for an existing inline model and, if present, calls its `render()` and returns it without applying new options. Otherwise it resolves `path` from `opts.path` or `nvim_buf_get_name(bufnr)`, rejects removed keys, resolves `at` and `mode` from `opts` or `integrations.wrfm`, runs `check_placement()`, requires a non-nil `at`, creates the model through `wrfm.from_file(path, opts)`, marks `inline = true`, sets `inline_bufnr`, `owns_buffer = false`, `bufnr = bufnr`, `placement = at`, `mode = mode`, registers the cursor-follow hook when `at == "cursor"`, and calls `render()`.

`wrfm.detach(bufnr)` walks the registry backwards and calls `clear()` on models with `inline == true` and `inline_bufnr == bufnr`. `wrfm.clear(id)` walks backwards and clears every matching model; `clear()` unregisters a model and clears `wrfm.current` when it points at that model.

Implementation: [init.lua], [model.lua].

## Canvas resolution and view framing

`Model:_resolve_size()` returns early when both `width` and `height` are already cached. It chooses the base window as the valid `anchor_win`, else the valid `host_win` captured at construction, else the current window, and reads that window's width and height. Terminal bounds are `max(columns - 2, 1)` columns and `max(lines - cmdheight - 2, 1)` rows.

For an explicit `width_opt` the size is `width_opt`; for an explicit `height_opt` the size is `height_opt`. Derived width uses `pct_w = model max_w_pct or config max_width_window_percentage or 80`, computes `capped_w = floor(base_window_width * pct_w / 100)`, starts from `config.default_width` when set or `capped_w` otherwise, and unless `ignore_max_size` applies `min(value, capped_w)` and `min(value, config.max_width or infinity)`. Derived height follows the same rule with `max_h_pct`, `max_height_window_percentage`, `default_height`, and `max_height`. Finally both dimensions are clamped to `[1, terminal bound]`. Explicit dimensions therefore ignore percentage and absolute caps; `ignore_max_size` affects derived dimensions.

`Model:_view()` calls `_resolve_size()`, computes `px_h = height * 4`, and resolves `ref_h = self:_ref_height() or px_h`. `Model:_ref_height()` returns nil for non-inline models and popup-mode inline models, and `term.text_lines() * 4` for overlay-mode inline models; `term.text_lines()` is `max(lines - cmdheight - statusline_rows, 1)` where `statusline_rows` is 1 when `laststatus` is 2 or 3 and 0 otherwise.

Auto-fit extent is cached by `vertices` table identity: a new geometry table from reload invalidates the cache. `renderer.model_extent()` returns the geometric mean of the three bounding-box side lengths, each clamped to at least `1e-9`. `renderer.frame_distance(extent, ref_h, canvas_h, fov_deg)` returns `extent / tan(fov/2) * 2 * (ref_h / canvas_h)` when both heights are passed (ratio is 1 when `ref_h == canvas_h`). `Model:_view()` passes `ref_h`, `px_h`, and `fov`; when `dist_opt` is nil the view's `dist` is that auto-fit value, else it is the pinned distance. Floats, bound buffers, and popups therefore frame the canvas; overlay-mode inline previews frame the editor text area, so the canvas crops a fixed-scale projection and resizing the editor changes the art scale while resizing a canvas only changes the crop.

`Model:_relayout()` is called by `VimResized` for every model and by `WinResized` for anchored floats whose anchor window was resized. It returns early when both dimensions were explicit and the model is not an overlay-mode inline preview; otherwise it clears `width`/`height`, re-resolves size, repositions/resizes a live float through `window_util.float_config()` (dropping relative/win/row/col when the user manually moved the float so its position survives), and schedules one repaint.

`Model:render(geometry)` first defers to `VimEnter` when `vim.v.vim_did_enter == 0`, then returns false when the global switch is off or the command-line window is open, applies `geometry` (`_apply_geometry()` updates `width_opt`/`height_opt`, clears the cached canvas, updates `x_off`/`y_off`, and repositions a live float), and then dispatches to the view channel: inline popup, inline overlay, owned float (creating the scratch buffer and window, then `_paint`), or bound buffer (validating the buffer, snapshotting its lines and `modifiable` value once, resolving size, then `_paint`). After a successful draw it starts the spin timer when `auto_spin` and the model is alive, starts the disk watcher when `watch` is true and `watch_started` is not truthy, and starts the buffer watcher when the model is inline, `watch` is true, and `buf_watching` is not truthy.

Implementation: [model.lua], [window.lua], [term.lua].

## Projection and rasterization

`renderer.rotation(pitch, yaw)` builds the closed-form world-to-view matrix used by both static frames and initial live frames; the live view keeps a 3×3 row-major `rot` matrix. `Model:_spin_local(d)` computes `rot = mat_mul(rot, rot_y(d))`, which post-multiplies a rotation around the model's own Y axis (wireforge's Space spin), and normalizes `yaw`. `Model:set_pitch(degrees)` computes the delta against stored radians and pre-multiplies `rot_x(delta)`, which rotates around the world X axis, then stores the normalized radians.

`renderer.project(vertices, rot, dist, ref_h, fov_deg)` sets `focal = (ref_h / 2) / tan(fov_deg / 2)`, computes depth `dist - (r20*x + r21*y + r22*z)`, marks vertices with depth `<= 0.1` invisible, and projects visible vertices to `xs = focal * (r00*x + r01*y + r02*z) / depth` and `ys = focal * (r10*x + r11*y + r12*z) / depth` with +y up. Edges are skipped when either endpoint is invisible.

`renderer.rasterize()` maps the canvas to `px_w = width * 2`, `px_h = height * 4` dot dimensions, expands the grid by any requested bleed, and builds the clip rectangle from the outer edges of the outermost cells using `bleed_rect()`. Dot coordinates are canvas-anchored through `dot_to_screen()`, so bleeding widens which dots survive without rescaling the projection. Each edge is clipped with Cohen-Sutherland region codes, snapped to integer dot columns/rows with round-half-away-from-zero, walked by Bresenham (`walk_line_low`/`walk_line_high`, direction-sensitive for diagonal tie-breaks), and painted into a cell's braille bitmask (`DOT_BIT` maps the Unicode dot order for `(x % 2) + 2 * (y % 4)`). `raster_lines()` converts cells to Unicode braille characters, keeps leading blank cells, right-trims each row, and `render_frame()` returns exactly `height` lines with no bleed.

`renderer.footprint()` projects and snaps the same endpoints against an unclipped sentinel rectangle, skips invisible edges, and extends the occupied box by each edge's endpoint cell box (`floor(min/max dot / 2)`, `floor(min/max dot / 4)`). `Model:footprint()` calls it with `_view()`, and `Model:overflows()` compares the occupied box with `[0, width - 1]` and `[0, height - 1]`.

Implementation: [renderer.lua].

## Display channels

`Model:_repaint()` dispatches on the model kind: inline popup calls `_repaint_popup()`, inline overlay calls `_render_inline()`, every other model calls `_paint()`. `_paint()` renders `renderer.render_frame(self, self:_view())`, temporarily sets the buffer modifiable, writes all lines with `nvim_buf_set_lines()`, restores `modifiable`, clears the shared `inline_ns` namespace, and adds one `WrfmPreview` highlight over each line.

Float models own a scratch buffer created by `_ensure_window()` with `buftype = "nofile"`, `bufhidden = "wipe"`, `swapfile = false`, and `modifiable = false`; its name is `wrfm://<path>` when `nvim_buf_set_name` succeeds. The float is opened non-focusable, not entered, `style = "minimal"`, `noautocmd = true`, with a rounded border and centered filename title when `border` is true, or border `none` with `winhighlight = "NormalFloat:Normal,FloatBorder:Normal"` when false.

Bound models have `owns_buffer = false` and `bufnr = options.buffer`. Their first `render()` stores `{ modifiable, lines }` in `restore`, then `_paint()` overwrites the buffer with braille lines; `hide()`, `clear()`, and `disable()` restore the snapshot. Deleted bound buffers are rejected with `wrfm: bound buffer is not valid` on render, and the lifecycle sweep clears the model after `BufEnter`/`TabEnter`/`WinClosed`.

Implementation: [model.lua].

## Inline compositing

`Model:_overlay_origin()` reads `placement`: nil returns nil; `"cursor"` finds the first window displaying `inline_bufnr` with `vim.fn.win_findbuf()`, takes its cursor row minus one (clamped at 0) as the line, and returns column 0; a table returns `at.line` and `at.col or 0`. The origin is a visual cell position: `col` indexes the same visual columns as braille cells and `virtcol.scan()` converts them to byte offsets.

`Model:_bleed(view)` returns nil unless `overflow == "visible"`. Otherwise it calls `renderer.footprint()` and returns `left = max(0, -min_col)`, `right = max(0, max_col - (width - 1))`, `top = max(0, -min_row)`, and `bottom = max(0, max_row - (height - 1))`. `_render_inline()` clears the previous frame, resolves the origin and warns once when it is nil, rasterizes with `_bleed(view)`, builds overlay segments, and caps the frame at `MAX_OVERLAY_EXMARKS = 512`: above the cap it warns once, clears the frame, re-rasterizes without bleed, and rebuilds the clipped segments.

`Model:_build_overlay(bufnr, raster, origin_line, origin_col)` iterates raster rows and cells. A cell is ignored when its buffer line is outside `[0, line_count - 1]`. For each line it scans the buffer text once with `virtcol.scan(text, tabstop)` into `occupied` visual columns and `byte_at` start offsets. `z_order = "text"` drops cells whose visual column is occupied by a visible glyph; spaces and tab interiors are not occupied. A painted cell can start a run only when `byte_at[col]` exists (the first column of a glyph, space, or tab); if a run is already open, the cell still appends braille so the string spans non-startable columns. Gaps flush the run. Each run becomes `{ line, col = byte_col, text }`, and `_render_inline()` places one extmark per run with `virt_text = { { text, "WrfmPreview" } }`, `virt_text_pos = "overlay"`, and `hl_mode = "replace"`; failed placements are skipped with `pcall`, and successful ids are stored in `inline_extmark_ids`.

`virtcol.scan(text, tabstop)` walks codepoints with `vim.fn.strchars`/`strcharpart`: tab width is `tabstop - (col % tabstop)`, space width is 1, other characters use `vim.fn.strwidth` (combining marks width 0). `byte_at` records the byte offset at the first column of every positive-width character; `occupied` marks every column of non-space, non-tab characters. Window decorations such as signcolumn, number column, `listchars`, and conceal are not part of the scan; `listchars`-rendered whitespace is the acknowledged gap that can make the model paint over displayed whitespace.

`mode = "popup"` skips the overlay path entirely. `_render_popup()` closes any existing popup, renders a frame into a fresh `nofile`/`wipe` scratch buffer, highlights it with `WrfmPreview`, and opens a non-focusable, single-bordered window at `relative = "cursor"`, `row = 1`, `col = 0`, width `min(model.width or 40, floor(editor columns / 2))`, height `model.height or #lines`. `_repaint_popup()` rewrites the popup buffer in place when the popup exists; `_follow_cursor()` reopens the popup at the new cursor, while overlay models re-render their extmarks. Cursor-follow autocmds live in `wrfm.cursor_follow` and are created lazily by `_ensure_cursor_follow()` when `attach()` resolves `at = "cursor"`; the callback scans models in the moved buffer and calls `_follow_cursor()` for inline models whose placement is `"cursor"`.

Implementation: [inline.lua], [virtcol.lua].

## Watch channels

`Model:_start_watch()` runs once per model (`watch_started` guards it). It normalizes the source path, watches the parent directory with `uv.new_fs_event()` and filters callbacks by the source basename (so editors that replace files by rename still trigger), and falls back to `uv.new_fs_poll()` on the file every `POLL_INTERVAL_MS = 2000` ms when starting the directory watcher fails; if the poller also fails, `watch_started` is reset and the model stays static. After starting either mechanism it records `last_stat = { mtime, size }`.

`_queue_reload()` restarts one `debounce` timer for `RELOAD_DEBOUNCE_MS = 150` ms and schedules `_reload()`. `_reload()` returns when `watch_started` is false; if `uv.fs_stat(path)` is nil it warns once `wrfm: model file disappeared, keeping last view: <path>` and stops the watcher; if `stat_key(stat)` (`mtime.sec:mtime.nsec:size`) matches `last_stat` it returns; if opening the file fails it warns once `wrfm: cannot reread '<path>': <error>` and keeps the watcher; it then computes `text_key(text)` (trailing whitespace stripped) and returns without parsing when it matches `last_text` (updating `last_stat` so later real changes register). A parse failure warns once `wrfm: reload of '<path>' failed (<error>), keeping last view` and leaves the geometry untouched; success swaps `vertices`/`edges`, updates `last_text`/`last_stat`, resets `reload_warned`, and calls `_schedule_paint()`. Existing view state (orientation, fov, pinned distance, spin, id, namespace, watch) is never replaced.

`_start_buf_watch()` attaches to the host buffer with `nvim_buf_attach(bufnr, false, { on_lines, on_detach })` only when the model is inline and `watch` is true. `on_lines` returns `false` to stay attached and calls `_queue_buf_reload()`, which restarts `buf_debounce` for 150 ms and schedules `_buf_reload()`. `_buf_reload()` reads the buffer lines, computes the same `text_key`, returns when it matches `last_text`, parses with `pcall`, warns once `wrfm: buffer edit failed to parse (<error>), keeping last view` on failure, and otherwise swaps geometry and calls `_schedule_paint()`. The buffer and disk channels intentionally share `last_text`, so saving content already shown by the buffer channel updates `last_stat` without repainting and editing back to the shown text is a no-op.

`hide()` leaves both watchers running; `clear()` calls `_stop_watch()`, which stops/closes `debounce`, `watcher`, `poll`, and `buf_debounce`, detaches `inline_bufnr` when `buf_watching` is set, resets `watch_started = false`, and clears `reload_warned`. Reload events that arrive while a model is hidden or rendering is disabled still update geometry; `enable()` or `show()` then renders the newest geometry. `_schedule_paint()` coalesces bursts with the `_paint_pending` flag and one `vim.schedule()` callback per event-loop turn.

Implementation: [watcher.lua].

## Lifecycle, registry, and global switch

| State | Entered by | Present resources | Leaves through |
| --- | --- | --- | --- |
| Registered, unrendered | `wrfm.from_file()` | Entry in `wrfm.models`; `wrfm.current`; no window, timer, or watcher. | `render()`, `clear()`. |
| Visible float | `render()` on an owned buffer | `winid`, scratch `bufnr` (`wrfm://<path>`), timer when `auto_spin`, disk watcher when `watch`. | `hide()`, `clear()`, user window close (next tick or stale sweep). |
| Visible bound | `render()` with a host buffer | Host `bufnr` overwritten, `restore` snapshot, timer, disk watcher. | `hide()`, `clear()`, `disable()`, host buffer delete (stale sweep). |
| Visible inline overlay | `render()` on `inline = true`, non-popup mode | `inline_bufnr`, extmark ids in `inline_ns`, timer, disk watcher, buffer watcher when `watch`. | `hide()`, `clear()`, `detach()`, host buffer delete (stale sweep). |
| Visible inline popup | `render()` on `inline = true`, `mode = "popup"` | Same as overlay plus `popup_winid` and its scratch buffer; no extmarks. | `hide()`, `clear()`, `detach()`, host buffer delete (stale sweep). |
| Hidden | `hide()` or `wrfm.disable()` | Registered entry, preserved camera/spin/watch state, watchers if already started; timer closed, views closed, inline extmarks cleared, bound buffer restored, popup closed, focus/suspend flags cleared. | `show()`, `render()`, `enable()`, `clear()`. |
| Cleared | `model:clear()`, `wrfm.clear()` | None; removed from `wrfm.models`; `wrfm.current` cleared when it pointed here. | — |

`wrfm.enable()` sets `wrfm.enabled = true` and calls `render()` on every registered model in order. `wrfm.disable()` sets it false and calls `hide()` on every model, restoring bound buffers and closing views while keeping the registry and started watchers. `from_file()` and `attach()` remain callable while disabled; `render()` returns false immediately when disabled. `wrfm.hide(id?)` and `wrfm.show(id?)` filter the registry by exact `id`; `wrfm.clear(id?)` clears every match, and `get_models()` filters by `window`, `buffer`, or `namespace` conjunctively.

`Model:_teardown(opts)` is shared by `clear()` (`destroy = true`) and `hide()` (`destroy = false`): it stops and closes the spin timer, clears inline extmarks, closes the popup, closes the float window, restores or deletes the buffer according to `owns_buffer`/`restore`, drops `restore`, clears `winid`, and clears the focus/suspend pause flags. With `destroy = true` it also drops `bufnr`, calls `_stop_watch()`, and calls `wrfm._unregister(self)`. Hiding an owned float deletes its scratch buffer and sets `bufnr = nil`; showing it creates a fresh scratch buffer and reuses the still-running watcher because `watch_started` remained true.

Implementation: [init.lua], [model.lua].

## Autocmd groups and timers

`wrfm.resize` is created lazily on first registration: `VimResized` schedules `_relayout()` for every model (snapshot array), and `WinResized` schedules relayout for models whose `anchor_win` appears in `event.data.windows` (or `vim.v.event.windows`). `wrfm.lifecycle` is created lazily on first registration: `FocusLost` and `VimSuspend` stop active timers and set `_focus_stopped`/`_suspend_stopped`; `FocusGained` and `VimResume` clear the matching flag and restart the timer only when `wrfm.enabled`, `auto_spin`, and `_alive()` hold; `TabEnter`/`BufEnter`/`WinClosed` schedule `sweep_stale()`, which clears inline models whose `inline_bufnr` is invalid, floats whose `winid` is invalid or shows another buffer, anchored floats whose anchor window is invalid or shows another buffer than `anchor_buf`, and bound models whose `bufnr` is invalid.

`wrfm.integrations` is rebuilt by `wrfm.setup()` (when an `integrations` table is present) and armed at plugin load: when `enabled` is false, `_ensure_integration_hooks()` deletes the group; when true, it creates a `FileType` autocmd with `pattern = cfg.filetypes` whose callback skips unnamed buffers, warns once when `cfg.at` is nil, and otherwise calls `wrfm.attach(bufnr, { path = buffer_name, at = cfg.at, mode = cfg.mode })` under `pcall` with a warning on failure. With `clear_in_insert_mode` true it also creates `InsertEnter` and `InsertLeave` autocmds with the same `cfg.filetypes` pattern list: `InsertEnter` clears inline previews and closes popups for matching inline models, and `InsertLeave` re-renders them. `wrfm.cursor_follow` is created lazily by `_ensure_cursor_follow()` when an inline model is attached with `at = "cursor"`; it has no filetype pattern and re-anchors matching models on `CursorMoved` and `CursorMovedI`. `plugin/wrfm.lua` creates an ungrouped `ColorScheme` autocmd that re-applies the configured `WrfmPreview` value.

Spin timers are one `uv.new_timer()` per model (`Model:_start_timer()`): when started, the timer is stopped and restarted with delay 0 and interval `max(1, floor(1000 / max(config().fps, 1)))` ms; each callback schedules `_tick()` on the main loop. `_tick()` returns early when rendering is disabled or the command-line window is open, clears the model when `_alive()` is false, returns without spinning when `pause_spin_when_unfocused` is true and the host is not focused, and otherwise calls `_spin_local(spin_speed)` and `_repaint()`. `Model:_window_focused()` compares the current window's buffer for inline and bound models, and compares the current window against the valid anchor/host window for floats.

Implementation: [init.lua], [plugin/wrfm.lua], [model.lua].

## Failure mapping

| Condition | Mechanism response | Exact message owner |
| --- | --- | --- |
| `setup()` receives unknown, removed, or invalid configuration | Raises before applying the validated value; existing config remains readable. Unknown top-level keys are rejected before the merge loop; removed/unknown integration keys are rejected while walking the integrations table. | [PROTOCOL.md], `Message catalog`. |
| `from_file()` cannot open or parse the source | Raises; `wrfm.from_file()` has not registered a model yet, so the registry is unchanged. | [PROTOCOL.md], `Message catalog`. |
| `attach()` has no resolved placement, a non-cursor popup, malformed placement, removed key, or unnamed buffer | `check_placement()` or the path check raises before `from_file()` runs; nothing is registered or attached. | [PROTOCOL.md], `Message catalog`. |
| Inline model reaches `_render_inline()` with no placement | `_overlay_warn()` sets `_overlay_warned` and calls `vim.notify_once`; the frame paints nothing and `render()` still returns true. | `inline.lua`. |
| Overlay segment count exceeds 512 | `_overlay_warn()` warns once, clears and re-rasterizes without bleed, and paints the clipped frame. | `inline.lua`. |
| Disk or buffer parse failure | `_reload_warn()` sets `reload_warned` and calls `vim.notify_once`; geometry stays at the last good `vertices`/`edges`; a later success clears `reload_warned`. | `watcher.lua`. |
| Source file disappears while watching | Warn once, keep the last frame, call `_stop_watch()`. | `watcher.lua`. |
| Disk reread fails while the file exists | Warn once, keep the watcher and last frame; the next stat change retries. | `watcher.lua`. |
| Neither `fs_event` nor `fs_poll` can start | Reset `watch_started = false` and continue as a static snapshot with no notification. | `watcher.lua`. |
| Auto-attach fires with `enabled = true`, `at = nil` | `vim.notify_once` warning; no model is attached. | `init.lua`. |
| Auto-attach calls `attach()` and it raises | `pcall` catches and `vim.notify_once` warns `wrfm: auto-attach failed: ...`. | `init.lua`. |
| Bound buffer deleted | `render()` raises `wrfm: bound buffer is not valid`; stale sweep clears the model on the next `TabEnter`/`BufEnter`/`WinClosed`. | `model.lua`, `init.lua`. |
| Float closed by the user, anchor window switches buffer, or host buffer deleted | Spinning models clear on the next tick when `_alive()` fails; all models are checked by `sweep_stale()` on `TabEnter`/`BufEnter`/`WinClosed`. | `model.lua`, `init.lua`. |
| `render()` while disabled, before `VimEnter`, or with the command-line window open | Returns false; pre-UI calls are re-queued on `VimEnter`; no window opens. | `model.lua`. |
| `wrfm` CLI missing | Health reports a warning and report notes `not on PATH`; runtime never invokes the CLI. | `health.lua`, `report.lua`. |

Message templates live in [PROTOCOL.md].

## Design decisions

**Placement is a precondition.** An inline preview paints into cells the host buffer already owns, so `wrfm.attach()` raises rather than choosing a default position, and an unplaced model reached through another path warns once and paints nothing. `:WrfmHere` supplies `at = "cursor"` because the command itself is the placement request; the `integrations.wrfm` FileType hook defaults to `at = nil` and attaches nothing until a position is named. This matches image.nvim's rule that render happens where the document asks for it, never as a side effect of displaying a buffer.

**Overlay replaces virtual lines.** Inline previews paint `virt_text` overlay extmarks on real buffer lines rather than `virt_lines` that push buffer text apart. The source text stays in place, scrolls normally, and is never reflowed; the cost is that overlay cells cannot exist outside the buffer's actual lines and columns, cannot start inside wide glyphs or tab interiors, and need explicit `overflow`/`z_order` rules for collisions.

**The editor frames overlay views.** An overlay preview uses the editor text area as its viewport (`ref_height = term.text_lines() * 4`) while the canvas is only a crop box. Resizing a split reveals or crops art without rescaling it, and `overflow = "visible"` overlap geometry stays stable across layout changes. Floats, bound buffers, and popups keep the CLI semantics where the canvas itself is the viewport, so golden fixture framing applies unchanged.

**Explicit sizes and derived sizes have different caps.** `width`/`height` are direct requests and are clamped only by terminal dimensions; derived sizes go through percentage caps, `default_width`/`default_height`, absolute caps, and the per-model `ignore_max_size` escape hatch. The default base window is the anchor window, the window focused at construction, or the current window, so a model created for a dashboard still has a sensible size after focus moves.

**Loud removal of obsolete keys.** Pre-1.0 configurations fail loudly: `only_render_at_cursor` and `cursor_mode` raise with the replacement instead of being ignored, and `from_file({ buffer = ... })` warns once and points at `wrfm.attach()`. `setup()` rejects unknown keys and unknown integration options so typos surface at load time; values that affect the render path (`overflow`, `z_order`, `fov`) are validated wherever they are written down.

**Distance and field of view are independent.** `fov` changes how much of the world the viewport shows, while `distance` changes how far the camera sits and how strong perspective is. Auto-fit computes a geometric-mean bounding-box extent and frames it with a fixed margin of 2 at the current field of view and viewport height; the extent cache is invalidated by vertex-table identity on reload. Inline overlays therefore scale with editor height, and widening `fov` grows the art without flattening depth.

**Natural overlay boundaries and a segment cap.** Overlay composition never paints empty cells (which would erase text underneath), never fills gaps with spaces, and clips runs at cells without a buffer row or column; `z_order = "text"` drops cells whose visual columns hold visible glyphs while treating spaces and tabs as free. A run may cross a wide glyph's second column or a tab interior because the braille string lays out one cell per visual column and only its first cell needs a placeable byte offset. When the segment count passes 512, the model warns once and falls back to a clipped canvas render for that frame instead of paying unbounded extmark cost.

**Highlight by group name.** Every view references `WrfmPreview` by name at draw time, so changing `highlight` or re-applying on `ColorScheme` recolors live views without re-rendering. Hex values paint a literal foreground; other strings link to a theme group. Unconfigured defaults use `default = true` so a colorscheme's own `WrfmPreview` definition still wins, while explicit `setup()`/`set_highlight()` values force the definition.

**Directory watch with dual-channel dedup.** Watching the source's parent directory catches atomic rename replacements that file-level events miss; a 2-second poller is the fallback for filesystems without `fs_event`, and the model becomes a static snapshot if both fail. Disk and buffer channels share a trailing-whitespace-stripped `last_text` key and a parse-first swap, so unsaved buffer edits preview live while saves do not repaint, parse errors keep the last good frame with one warning, and reload preserves all view state. Watchers survive `hide()` so `show()`/`enable()` present current geometry.

**Process-local registry and switch.** All state is in-memory: `wrfm.models` holds live models, `wrfm.current` tracks the most recent one, and `wrfm.enabled` is a single global switch that hides views and suppresses `render()` while keeping `from_file()` legal. `:Wrfm` uses a deterministic `file:<path>` id so repeated calls reuse one viewer; `from_file()` reuses any live explicit `id` and ignores the other options of that repeat call. `hide()` preserves camera, spin, and watch state while `clear()` tears down timers, watchers, buffers, and registry entry.

**Decorations never take focus.** Viewer floats and cursor popups are non-focusable and opened without entering, so keys stay in the user's window; closing happens through `:WrfmClear` or `model:clear()`. Rendering before Neovim's UI exists defers to `VimEnter` so derived sizes clamp against known terminal dimensions, and rendering during the command-line window is skipped because opening windows there raises inside scheduled callbacks.

User-visible behavior: [SPEC.md]; field contracts: [PROTOCOL.md].

## Known limits and implementation gaps

Braille resolution is fixed at 2 × 4 dots per cell with one foreground highlight group; the plugin does not use image protocols or draw backgrounds. Inline overlays are constrained to existing buffer rows/columns, cannot start runs inside wide glyphs or tab interiors, ignore `listchars`-rendered whitespace, paint at most one preview per buffer via `attach()`/`:WrfmHere`, and popups are capped at half the editor width. All model, registry, and watcher state is process-local and disappears on exit; the plugin does not write `.wrfm` files.

Two implementation gaps are visible in the current tree. First, `integrations.wrfm.clear_in_insert_mode` registers its `InsertEnter`/`InsertLeave` autocmds with the `filetypes` list as their pattern list, but those events match buffer file names rather than filetype names; with the default `filetypes = { "wrfm" }` the handlers do not match `*.wrfm` buffers, and a filename pattern such as `*.wrfm` breaks the FileType auto-attach pattern. Second, the `wrfm.cursor_follow` callback calls `_follow_cursor()` without checking `wrfm.enabled`, so after `wrfm.disable()` clears inline previews, a cursor movement can repaint an `at = "cursor"` preview even though `render()` returns false while disabled. Both are limitations of the current implementation rather than documented guarantees.

Implementation: [init.lua], [inline.lua]; field contracts: [PROTOCOL.md].

[PROTOCOL.md]: PROTOCOL.md
[SPEC.md]: SPEC.md
[INSTALL.md]: INSTALL.md
[wrfm.lua]: ../lua/wrfm.lua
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
[ftdetect/wrfm.lua]: ../ftdetect/wrfm.lua
[term.lua]: ../lua/wrfm/utils/term.lua
[window.lua]: ../lua/wrfm/utils/window.lua
[virtcol.lua]: ../lua/wrfm/utils/virtcol.lua
