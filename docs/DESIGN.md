# wrfm.nvim design

This document owns internals: module ownership, the display pipeline, target lifecycle, highlight and validation flow, failure mapping, and design decisions. User-visible behavior lives in [SPEC.md]; field contracts live in [PROTOCOL.md].

## Terms

A **wireframe** owns parsed `vertices` and `edges`, camera state (`rot`, `pitch`, `yaw`, `fov`, `distance`, `fit_dist`), requested and resolved canvas size (`req_width`, `req_height`, `width`, `height`), target fields (`winid`, `bufnr`, `anchor_win`, `anchor_buf`, `inline_buf`, `inline_extmark_id`), spin state, timer, and `_rendered`. A **target** is the selected display channel: `float` when `buffer` is absent, `inline` when `buffer` is set. The **registry** is the `wireframes` array in `init.lua`; the **sweep** clears rendered targets whose owning context disappeared.

## Module ownership

| Module | Owns |
| --- | --- |
| [init.lua] | Configuration defaults and validation, `setup`, `from_file`, `from_string`, `get_wireframes`, `clear`, registry, autocmd hooks, sweep and relayout dispatch. |
| [wireframe.lua] | Wireframe construction, option validation, camera state, spin timer, `render`, `clear`, `move`, `set_spin`, `frame`, visibility and target dispatch. |
| [float.lua] | Float layout and clamping, scratch buffer and window lifecycle, painting, anchor validation, close. |
| [inline.lua] | Inline validation, virtual-line extmark painting and clearing. |
| [renderer.lua] | Rotation matrices, projection, fit distance, clipping, dot snapping, Bresenham rasterization, braille text lines. |
| [parser.lua] | `.wrfm` grammar, comments, counts, vertex and edge validation, group markers. |
| [highlight.lua] | `WrfmPreview` resolution from hex color or link and `nvim_set_hl` application. |
| [validate.lua] | Shared positive-integer, integer, finite-number, boolean, and FOV checks. |
| [plugin/wrfm.lua] | User commands, load-time highlight, `ColorScheme` hook. |

Implementation: [init.lua], [wireframe.lua], [float.lua], [inline.lua], [renderer.lua], [parser.lua], [highlight.lua], [validate.lua], [plugin/wrfm.lua].

## Creation and render flow

`wrfm.from_file(path, options)` opens the file with `io.open`, reads it as one string, and calls the shared `create(text, path, options)` path; a read failure raises `wrfm: cannot read '<path>': <reason>` before parsing. `wrfm.from_string(text, options)` checks that `text` is a string and calls `create` directly. `create` calls `parser.parse(text)`, then `Wireframe.new(vertices, edges, options)`; option validation happens in `Wireframe.new`, after parsing succeeds. Successful creation sets `path`, appends the object to `wireframes`, and installs the autocmd group on the first object.

`Wireframe.new` rejects unknown option keys, the simultaneous `window` and `buffer` options, invalid window or buffer ids, non-integer `x`/`y`, negative inline `x`/`y`, invalid numeric fields, and invalid `id`; it defaults width and height from `config.default_width` and `config.default_height`, resolves the target (`window` records `anchor_win` and its current `anchor_buf`), computes `fit_dist = renderer.fit_distance(vertices, fov)`, and seeds `rot = renderer.rotation(pitch, yaw)`.

`Wireframe:render(geometry)` applies an optional geometry table (`width`, `height`, `x`, `y`; unknown keys raise), then validates the target: an inline target checks `buffer` validity and `0 <= y <= line_count`; a float re-binds `anchor_buf` to the current anchor window buffer and calls `float.sync`. It renders one frame with `renderer.render_frame(self, self:_view(self.width, self.height))`, paints it through the target, sets `_rendered = true`, and starts the spin timer when `spin` is true or stops it otherwise. `_view` passes `rot`, `pitch`, `yaw`, `dist = distance or fit_dist`, canvas `width`/`height`, and `fov_deg`.

`renderer.render_frame` maps the canvas to `px_w = width * 2` and `px_h = height * 4` dots, projects vertices with focal length `(px_h / 2) / tan(fov / 2)` and near plane `0.1`, clips edges with Cohen-Sutherland, snaps endpoints to dots, walks Bresenham, fills 2 × 4 braille masks, and right-trims each of the `height` lines. `renderer.fit_distance(vertices, fov)` returns `extent / tan(fov / 2) * 2` where `extent` is the geometric-mean bounding-box side, or `8` for empty geometry.

Implementation: [init.lua], [wireframe.lua], [parser.lua], [renderer.lua].

## Display targets

`float.layout` uses the editor grid (`vim.o.columns`, `max(vim.o.lines - vim.o.cmdheight, 1)`) or the anchor window's dimensions as bounds. With `border = true` it subtracts 2 cells per axis before clamping `width` and `height`; an omitted `x` or `y` is centered in the remaining span, and a numeric `x` or `y` is clamped to `[0, span]`. `float.sync` creates a scratch buffer (`buftype = nofile`, `bufhidden = wipe`, `swapfile = false`) on first use, opens or reconfigures a non-focusable `style = "minimal"` window with `noautocmd = true` and `focusable = false`, and sets `border = "none"` plus `winhighlight = "NormalFloat:Normal,FloatBorder:Normal"` when `border` is false. `float.paint` toggles `modifiable`, writes all frame lines, clears the `wrfm-float` namespace, adds `WrfmPreview` highlights, and restores `modifiable = false`.

`inline.paint` writes one extmark per frame in the `wrfm-inline` namespace. It anchors at row `y` with `virt_lines_above = true` when `y < line_count`; when `y == line_count` it anchors the last line with `virt_lines_above = false`. Each virtual line is a `{prefix, "Normal"}` chunk when `x > 0` followed by a `{line, "WrfmPreview"}` chunk; the extmark id is reused across frames. `inline.clear` deletes the stored extmark id, and no buffer line content is written.

`float.is_alive` requires the scratch buffer, float window, and shown buffer to remain valid and matching, plus a valid anchor window still showing `anchor_buf` when anchored. `inline.is_alive` requires the inline buffer to remain valid and `y <= line_count` after checking `y >= 0`.

Implementation: [float.lua], [inline.lua], [wireframe.lua].

## Target lifecycle and animation

`init._ensure_hooks` creates the `wrfm` augroup when the first wireframe is created. `WinClosed`, `TabEnter`, and `BufEnter` schedule `_sweep`; `VimResized` schedules `_relayout_all`; `WinResized` schedules `_relayout` for rendered anchored floats whose anchor window appears in `event.data.windows` or `vim.v.event.windows`. `_sweep` iterates a snapshot of the registry and calls `clear()` on rendered wireframes whose `_alive()` is false; `_relayout` checks `_alive()`, calls `float.sync` to recompute the canvas and window placement, and repaints.

A spin timer callback schedules `_tick` on the main loop only when `self.timer` still refers to that timer. `_tick` clears when `_alive()` fails, returns without rotating or painting when `_visible()` is false, then advances `rot` by `rot_y(spin_speed)`, normalizes `yaw`, and repaints. `_visible()` is `vim.fn.bufwinid(inline_buf) ~= -1` for inline targets and `nvim_win_get_tabpage(winid) == nvim_get_current_tabpage()` for float targets.

`clear()` stops and closes the timer, closes the float window and deletes its scratch buffer or deletes the inline extmark, and sets `_rendered = false`; the wireframe remains in the registry until `wrfm.clear` removes it. `set_spin` updates `spin` and starts or stops the timer when rendered; `move` updates `x`/`y`, rechecks liveness, re-syncs or validates the target, and repaints.

Implementation: [init.lua], [wireframe.lua], [float.lua], [inline.lua].

## Highlight and validation

`highlight.resolve` maps `#RRGGBB` to `{ fg = value }` and any other string to `{ link = value }`; non-strings raise `wrfm: highlight must be a string (hex color or group name), got %s` and malformed `#` values raise `wrfm: invalid hex color '<value>' (expected #RRGGBB)`. `highlight.apply` sets `WrfmPreview` with `default = true` unless `setup({ highlight = ... })` set the explicit flag, which applies `force = true` so the configured definition wins over a colorscheme's own `WrfmPreview`. `_apply_highlight` runs on module load, every `setup()`, and the plugin's `ColorScheme` autocmd.

`validate` owns the shared field checks (`positive_integer`, `integer`, `finite_number`, `boolean`, `fov`) and their messages. `setup` validates all supplied values and known keys before merging into `config`, then applies highlight and returns nil. `Wireframe.new` validates option keys and values before constructing the object; `render` and `frame` validate their geometry tables before touching a target.

Implementation: [highlight.lua], [validate.lua], [init.lua], [plugin/wrfm.lua].

## Failure mapping

| Condition | Mechanism | Owner |
| --- | --- | --- |
| Unknown config key or invalid config value | Raises before mutating `wrfm.config`. | [init.lua], [validate.lua], [highlight.lua] |
| Source file unreadable or malformed | Read failure raises `wrfm: cannot read ...` before parse; parser errors propagate with `wrfm:<line>:` or `wrfm:` text and nothing is registered. | [init.lua], [parser.lua] |
| Invalid wireframe option, geometry, or target | Raises before creating the wireframe or drawing; invalid `window`/`buffer`/`line` messages name the target. | [wireframe.lua], [float.lua], [inline.lua] |
| Target context disappears | Next sweep or spin tick calls `clear()`; the object stays registered and renderable again if its context returns. | [init.lua], [wireframe.lua] |
| Target hidden in another tab | Spin tick returns without rotating or painting. | [wireframe.lua] |
| Invalid frame or render geometry | Raises `wrfm: render geometry must be a table...`, `wrfm: unknown geometry field ...`, `wrfm: unknown frame field ...`, or field validation messages. | [wireframe.lua], [validate.lua] |

Message templates: [PROTOCOL.md].

## Design decisions

**One display object owns one target and one canvas.** A wireframe selects a float, a window-anchored float, an inline virtual-line target, or raw `frame()` output; the plugin has no file watcher, source preview, bound buffer, cursor mode, or management command beyond creation, listing, and clearing.

**Targets own their placement and cleanup.** Floats clamp to their anchor and clear when the anchor window or own window disappears; inline targets own virtual lines and clear when the buffer or insertion line disappears. `frame()` exists for hosts that own their own rendering loop.

**Camera state is fixed at creation.** Geometry, pitch, yaw, FOV, distance, and auto-fit distance are resolved when the wireframe is built; `render(geometry)` changes canvas and placement fields, while rotation changes through spin ticks. Reloading a `.wrfm` model means creating a new wireframe.

**Plain braille is the only output.** The renderer projects into a fixed 2 × 4 dot grid per cell and paints through one `WrfmPreview` group; there is no backend abstraction or image protocol. Highlight lookup by group name lets Neovim recolor existing displays on redefinition.

**Validation happens at entry points.** Config and wireframe constructors parse and validate their inputs once; `render` and `frame` validate their geometry tables; target liveness is checked at draw, sweep, and tick time because windows and buffers can disappear externally.

Implementation: [init.lua], [wireframe.lua], [float.lua], [inline.lua].

[SPEC.md]: SPEC.md
[PROTOCOL.md]: PROTOCOL.md
[init.lua]: ../lua/wrfm/init.lua
[wireframe.lua]: ../lua/wrfm/wireframe.lua
[float.lua]: ../lua/wrfm/float.lua
[inline.lua]: ../lua/wrfm/inline.lua
[renderer.lua]: ../lua/wrfm/renderer.lua
[parser.lua]: ../lua/wrfm/parser.lua
[highlight.lua]: ../lua/wrfm/highlight.lua
[validate.lua]: ../lua/wrfm/validate.lua
[plugin/wrfm.lua]: ../plugin/wrfm.lua
