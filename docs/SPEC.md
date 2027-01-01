# wrfm.nvim user guide

This document owns user-visible behavior: what each operation shows, which state it changes, and how configuration affects results. Field types and defaults live in [PROTOCOL.md]; module ownership and internal flow live in [DESIGN.md]; installation lives in [INSTALL.md].

## Terms

A **wireframe** is a parsed `.wrfm` model plus camera, canvas, and target options, created by `wrfm.from_file()` or `wrfm.from_string()`. Each registered wireframe has an `id` (`"wrfm-N"` by default) and, for file-backed objects, a `path`.

A **view** is one rendered frame: a canvas of `width` × `height` braille cells with a 2 × 4 dot grid per cell. A **float target** is a non-focusable floating window owned by the wireframe; an **inline target** is a block of virtual lines anchored to a buffer line; a **raw frame** is the `string[]` returned by `wireframe:frame()` without opening a window or touching a buffer.

Implementation: [wireframe.lua], [float.lua], [inline.lua].

## Display a model

`wrfm.from_file(path, options)` reads and parses a `.wrfm` file and registers a wireframe; `wrfm.from_string(text, options)` does the same from text. `wireframe:render(geometry)` paints the wireframe, opens or updates its target, and starts auto-spin when `spin` is true. `geometry` may carry `width`, `height`, `x`, and `y`; it updates the stored canvas or placement before drawing.

Without `window` or `buffer`, `render()` opens a centered float over the editor grid. Floats clamp the canvas to the anchor bounds. A float is non-focusable, uses `style = "minimal"`, and has no title. `border = false` (the default) opens a borderless float with `NormalFloat` and `FloatBorder` merged into `Normal`; `border = true` draws a rounded border.

`:Wrfm [file]` normalizes the file argument or uses the current buffer name and raises `wrfm: no file argument and current buffer is unnamed` when neither exists. The command reuses the wireframe id `file:<path>` and creates its wireframe with `border = true`. `:WrfmClear [id]` clears and unregisters every wireframe, or every wireframe with matching `id`.

Implementation: [init.lua], [wireframe.lua], [float.lua], [plugin/wrfm.lua].

## Placement

Pass `window = win` to anchor a float inside that window's text area instead of the editor grid. The anchor window must be valid at creation and render; the float is positioned relative to that window, clamps its canvas to the window dimensions (inset by 2 cells per axis when `border = true`), and clears itself when the window closes or shows another buffer. Any float clears when its own window is closed externally. `VimResized` recomputes every rendered float's layout; `WinResized` does the same for anchored floats whose anchor window changed size. Centered axes recenter and numeric axes stay clamped.

For a float, omitted `x` centers horizontally and omitted `y` centers vertically within the anchor; numeric values are 0-based offsets from the anchor's top-left corner and clamp to the available span. `move(x, y)` sets both axes and repaints when the target is alive.

Pass `buffer = bufnr` to display inline instead; `window` and `buffer` are mutually exclusive. The inline target paints `height` virtual lines at buffer line `y` (0-based insertion point before that line; `y == line_count` appends after the last line) with `x` leading spaces in the text area. Buffer text is never modified, empty lines work, and the target clears when the buffer becomes invalid or `y` exceeds the buffer line count. Inline targets require `x` and `y` to be non-negative integers.

`wireframe:frame(geometry)` returns rendered lines using the current rotation and camera state; `geometry` accepts only `width` and `height` overrides and does not mutate the stored canvas or target.

Implementation: [float.lua], [inline.lua], [wireframe.lua].

## Animation and camera

`spin`, `spin_speed`, `pitch`, `yaw`, `fov`, and `distance` configure the initial state; field defaults live in [PROTOCOL.md]. A spin tick multiplies the orientation matrix by a local Y rotation of `spin_speed` radians, normalizes `yaw`, and repaints. The timer interval is `max(1, floor(1000 / max(fps, 1)))` milliseconds.

`wireframe:set_spin(enabled?)` toggles or sets spin; enabling it on a rendered wireframe starts the timer immediately, and disabling it stops the timer. Spin skips frames while the target is not visible in the active tab: an inline buffer must be shown by a window in the current tab, and a float window must belong to the current tab. Clearing a display stops its timer. A wireframe is a static snapshot of the loaded geometry; `.wrfm` files and buffers are not watched, so changes require reloading and rendering again.

Implementation: [wireframe.lua], [renderer.lua].

## Appearance

Every render path uses the `WrfmPreview` highlight group. A `highlight` value matching `#RRGGBB` sets its foreground; any other string links `WrfmPreview` to that highlight group. The unconfigured default (`"Yellow"`) applies with `default = true`, so a colorscheme that defines `WrfmPreview` itself wins; a value supplied through `setup()` forces the definition. `plugin/wrfm.lua` re-applies the configured value on `ColorScheme`.

Braille output has a fixed 2 × 4 dot grid per cell and paints monochrome art through `WrfmPreview`; the plugin uses no image protocol. The canvas is clipped to its rectangle and each of the `height` output lines is right-trimmed.

Implementation: [highlight.lua], [renderer.lua], [plugin/wrfm.lua].

## Lifecycle and configuration

`setup(options)` validates every supplied key and value before merging into `wrfm.config`; unknown keys and invalid values raise without changing the config. Wireframe option defaults are read when a wireframe is created, `fps` is read when a spin timer starts, and `highlight` applies to the `WrfmPreview` group immediately. Because Lua omits nil entries, `setup({ distance = nil })` leaves an existing `distance` unchanged; assign `require("wrfm").config.distance = nil` to return to auto-fit.

`wireframe:clear()` stops the timer, closes the float window and deletes its scratch buffer or deletes the inline extmark, and marks the wireframe unrendered; the object stays registered and can be rendered again. `wrfm.clear(id?)` also unregisters matching objects. A target whose context disappears is cleared on `WinClosed`, `TabEnter`, `BufEnter`, or on the next spin tick.

**Each wireframe owns one target.** A float's scratch buffer is `nofile`, has `bufhidden = wipe`, and is not modifiable while painted; inline virtual lines require an existing buffer and a valid insertion line; clearing and Neovim exit remove owned windows and buffers, and the plugin writes no files or persisted state.

Implementation: [init.lua], [wireframe.lua], [float.lua], [inline.lua].

## Limits worth knowing

Braille resolution is fixed at 2 × 4 dots per cell with one monochrome highlight group; there is no image protocol, per-pixel background, or multi-color rendering. A wireframe has one target and one canvas; nested or mixed targets require separate wireframe objects. Inline displays cannot paint without an existing buffer, and spin pauses when the target is not visible in the active tab. The renderer and parser have no dependency outside Neovim and do not write files, start daemons, or persist state.

Implementation: [renderer.lua], [parser.lua].

[PROTOCOL.md]: PROTOCOL.md
[INSTALL.md]: INSTALL.md
[DESIGN.md]: DESIGN.md
[init.lua]: ../lua/wrfm/init.lua
[wireframe.lua]: ../lua/wrfm/wireframe.lua
[float.lua]: ../lua/wrfm/float.lua
[inline.lua]: ../lua/wrfm/inline.lua
[renderer.lua]: ../lua/wrfm/renderer.lua
[highlight.lua]: ../lua/wrfm/highlight.lua
[parser.lua]: ../lua/wrfm/parser.lua
[plugin/wrfm.lua]: ../plugin/wrfm.lua
