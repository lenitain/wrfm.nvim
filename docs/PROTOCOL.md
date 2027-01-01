# wrfm.nvim interface reference

This document owns the current field reference: the `.wrfm` grammar accepted by the parser, configuration and wireframe option fields, Lua API, methods, commands, highlight group, message templates, and fixed bounds. User-visible behavior lives in [SPEC.md]; mechanisms live in [DESIGN.md].

## `.wrfm` grammar

The [wireforge] project owns the `.wrfm` format and model tooling. `parser.parse(text)` accepts comments starting with `#`, whitespace-separated tokens, and several elements on one physical line.

| Token | Fields | Constraint |
| --- | --- | --- |
| `wrfm` | `1` | Must start the file; any other first tokens raise `wrfm:<line>: expected magic line 'wrfm 1', got '<token>'`. |
| `vertices` | `<N>` | Non-negative integer; must appear with `edges` before any `v`/`e`/`group` element. |
| `edges` | `<M>` | Non-negative integer; must appear with `vertices` before any body element. |
| `v` | `<x> <y> <z>` | Three finite numbers; `nan`, `inf`, and non-numbers are rejected. |
| `e` | `<i> <j>` | Two non-negative integer vertex indices; each must be less than the parsed vertex count. |
| `group` | `[name]` | Records a marker with its 1-based physical line and adds no geometry; a missing or reserved name (`v`, `e`, `group`) is recorded as `(unnamed)`. |

Parsed counts must match the declared `vertices` and `edges` numbers. `parse` returns `{ vertices = {{x,y,z}...}, edges = {{i,j}...}, groups = {{name,start_line}...} }`. Edge errors report the zero-based edge index (`k - 1`) rather than a line number.

Implementation: [parser.lua].

## Configuration fields

`wrfm.setup(options)` merges supplied fields into `wrfm.config`, a live table. Unknown keys raise `wrfm.setup: unknown option '<key>'`; `setup()` returns nil and validates all supplied values before changing `config`. Because Lua omits nil entries, `setup({ distance = nil })` leaves an existing `distance` unchanged; assign `require("wrfm").config.distance = nil` to return to auto-fit.

| Key | Type | Default | Contract |
| --- | --- | --- | --- |
| `highlight` | string | `"Yellow"` | `#RRGGBB` sets `WrfmPreview` foreground; any other string links the group. Validated in `setup()`. |
| `fps` | number | `60` | Spin timer frequency; interval is `max(1, floor(1000 / max(fps, 1)))` ms. Must be positive. |
| `spin` | boolean | `true` | Default auto-spin for new wireframes. |
| `spin_speed` | number | `0.02` | Radians added to the local Y rotation per tick. |
| `pitch` | number | `23` | Default initial pitch in degrees. |
| `fov` | number | `60` | Default field of view in degrees; valid range 0.1–179.9. |
| `distance` | number? | `nil` | Default camera distance; `nil` uses auto-fit. Must be positive when set. |
| `default_width` | integer | `60` | Default canvas width in braille cells. |
| `default_height` | integer | `24` | Default canvas height in braille cells. |

Implementation: [init.lua], [validate.lua], [highlight.lua].

## Wireframe options

`wrfm.from_file(path, options)` and `wrfm.from_string(text, options)` accept the following option fields. Unknown keys raise `wrfm: unknown option '<key>'`; `options` must be a table. `window` and `buffer` are mutually exclusive and raise `wrfm: pass either window or buffer, not both`.

| Option | Type | Default | Contract |
| --- | --- | --- | --- |
| `id` | string? | `"wrfm-N"` | Registry identity; must be a non-empty string. |
| `width`, `height` | integer? | `config.default_width`, `config.default_height` | Canvas size in braille cells; positive integers. Floats clamp to anchor bounds. |
| `x`, `y` | integer? | float: centered; inline: `0` | Float: 0-based offset from anchor top-left; an omitted axis centers. Inline: visual column and buffer line (non-negative integers). |
| `window` | integer? | `nil` | Anchor a float inside this valid window; records its current buffer as `anchor_buf`. |
| `buffer` | integer? | `nil` | Display inline in this valid buffer with virtual lines. |
| `border` | boolean | `false` | Draw a rounded float border; false merges `NormalFloat`/`FloatBorder` into `Normal`. |
| `spin` | boolean | `config.spin` | Start the spin timer on `render()`. |
| `spin_speed` | number | `config.spin_speed` | Radians added per spin tick. |
| `pitch`, `yaw` | number | `config.pitch`, `0` | Initial camera angles in degrees. |
| `fov` | number | `config.fov` | Field of view in degrees (0.1–179.9). |
| `distance` | number? | `config.distance` | Camera distance; `nil` auto-fits. Must be positive when set. |

`x` and `y` must be integers; inline targets additionally require both to be non-negative (`wrfm: x and y must be non-negative for buffer targets`). `window` and `buffer` values must be valid Neovim handles (`wrfm: window is not valid`, `wrfm: buffer is not valid`); pass concrete handles from `nvim_get_current_win()` or `nvim_create_buf()`, because `0` resolves to whatever window or buffer is current on each API call. Field type failures use the shared template in the message catalog.

Implementation: [wireframe.lua], [validate.lua].

## Lua module API

| Function | Signature | Returns | Contract |
| --- | --- | --- | --- |
| `setup` | `setup(options?)` | nil | Validate keys and values, merge into `wrfm.config`, apply highlight. Unknown or invalid values raise before mutation. |
| `from_file` | `from_file(path, options?)` | wireframe | Read and parse a `.wrfm` file, create and register a wireframe, and return it. Does not render. |
| `from_string` | `from_string(text, options?)` | wireframe | Parse `.wrfm` text and create and register a wireframe. Does not render. |
| `get_wireframes` | `get_wireframes()` | wireframe[] | Return a shallow copy of the registry in creation order. |
| `clear` | `clear(id?)` | nil | Call `clear()` on every matching registered wireframe and remove it from the registry; omitted `id` matches every wireframe. |

The module exposes `require("wrfm").config` (the live `WrfmConfig` table).

Implementation: [init.lua].

## Wireframe methods and fields

| Member | Signature | Returns | Contract |
| --- | --- | --- | --- |
| `render` | `render(geometry?)` | nil | Apply optional `geometry` (`width`, `height`, `x`, `y`), validate the target, paint one frame, and start or stop the spin timer according to `spin`. |
| `clear` | `clear()` | nil | Stop the timer and remove the displayed target; the object stays registered and can be rendered again. |
| `move` | `move(x, y)` | nil | Validate integers (inline targets require non-negative values), update `x`/`y`, and reposition and repaint when currently displayed and alive. |
| `set_spin` | `set_spin(enabled?)` | nil | Toggle `spin` when `enabled` is nil or set it; starts or stops the timer when rendered. |
| `frame` | `frame(geometry?)` | string[] | Render the current rotation and camera state as braille lines; optional `geometry` accepts only `width` and `height` and does not mutate the wireframe. |

`render(geometry)` rejects unknown fields with `wrfm: unknown geometry field '<key>'`; `frame(geometry)` rejects unknown fields with `wrfm: unknown frame field '<key>'`. Both reject non-table geometry. A wireframe exposes `id` (string) and `path` (source path for `from_file`; nil for `from_string`).

Implementation: [wireframe.lua].

## Commands

| Command | Arguments | Contract |
| --- | --- | --- |
| `:Wrfm` | `[file]` | Use `vim.fs.normalize(vim.fn.expand(arg))` when an argument is given, otherwise the current buffer name; an empty path raises `wrfm: no file argument and current buffer is unnamed`. Reuses a wireframe whose id is `file:<path>`, otherwise creates one with `id = "file:" .. path` and `border = true`, then renders it. Completion is `file`. |
| `:WrfmClear` | `[id]` | Call `wrfm.clear(id)` when an argument is given, otherwise `wrfm.clear()`. |

Implementation: [plugin/wrfm.lua].

## Highlight group

`WrfmPreview` is the single highlight group used by float lines and inline virtual lines. `highlight.resolve(value)` accepts a string: a value matching `^#[%x][%x][%x][%x][%x][%x]$` becomes `{ fg = value }`; any other string becomes `{ link = value }`. Non-strings raise `wrfm: highlight must be a string (hex color or group name), got <type>`; malformed `#` strings raise `wrfm: invalid hex color '<value>' (expected #RRGGBB)`.

`highlight.apply(value, opts)` calls `nvim_set_hl(0, "WrfmPreview", definition)` and sets `default = true` unless `opts.force` is true. Explicit config through `setup({ highlight = ... })` sets the force flag; unconfigured defaults remain theme-friendly. `plugin/wrfm.lua` applies the configured value at load and on `ColorScheme`.

Implementation: [highlight.lua], [plugin/wrfm.lua].

## Message catalog

Templates use Lua `string.format` placeholders; `<...>` marks concatenated runtime text.

| Template | Raised when |
| --- | --- |
| `wrfm.setup: options must be a table, got %s` | `setup()` receives a non-table argument. |
| `wrfm.setup: unknown option '%s'` | `setup()` receives an unknown key. |
| `wrfm: %s must be %s, got %s` | Shared validator rejects a field; expected text is `a positive integer`, `an integer`, `a finite number`, or `a boolean`. |
| `wrfm: fov must be a number from 0.1 to 179.9, got %s` | `fov` is outside the allowed range or not numeric. |
| `wrfm: fps must be positive, got %s` | `setup({ fps = ... })` is zero or negative. |
| `wrfm: distance must be positive, got %s` | Config or wireframe `distance` is zero or negative. |
| `wrfm: highlight must be a string (hex color or group name), got %s` | `highlight` is not a string. |
| `wrfm: invalid hex color '%s' (expected #RRGGBB)` | `highlight` starts with `#` but is not six hex digits. |
| `wrfm: cannot read '%s': %s` | `from_file()` cannot open the source file. |
| `wrfm: from_string expects model text, got %s` | `from_string()` receives a non-string. |
| `wrfm: options must be a table, got %s` | Wireframe options are not a table. |
| `wrfm: unknown option '%s'` | Wireframe receives an unknown option key. |
| `wrfm: pass either window or buffer, not both` | Both target options are set. |
| `wrfm: buffer is not valid` / `wrfm: window is not valid` | Target handle is invalid at construction or render. |
| `wrfm: x and y must be non-negative for buffer targets` | Inline `x` or `y` is negative at construction or move. |
| `wrfm: id must be a string, got %s` / `wrfm: id must not be empty` | Explicit `id` is invalid. |
| `wrfm: render geometry must be a table, got %s` | `render(geometry)` receives a non-table. |
| `wrfm: unknown geometry field '%s'` | `render(geometry)` contains an unsupported field. |
| `wrfm: x must be non-negative for buffer targets, got %s` / `wrfm: y must be non-negative for buffer targets, got %s` | Inline `render(geometry)` supplies a negative coordinate. |
| `wrfm: frame geometry must be a table, got %s` | `frame(geometry)` receives a non-table. |
| `wrfm: unknown frame field '%s'` | `frame(geometry)` contains an unsupported field. |
| `wrfm: line %d is out of range (buffer has %d lines)` | Inline `render()` receives `y > line_count`. |
| `wrfm: no file argument and current buffer is unnamed` | `:Wrfm` has no argument and the current buffer is unnamed. |
| `wrfm:%d: invalid %s '%s'` | Parser rejects a non-finite/non-numeric count or coordinate (`vertices count`, `edges count`, `vertex x/y/z`). |
| `wrfm:%d: %s must be a non-negative integer, got '%s'` | Parser rejects a negative or fractional count or edge index. |
| `wrfm:%d: expected magic line 'wrfm 1', got '%s'` | First tokens are not `wrfm 1`. |
| `wrfm:%d: expected counts 'vertices <N> edges <M>'` | A counts-stage token is neither `vertices` nor `edges`. |
| `wrfm:%d: 'v' needs exactly three coordinates` | `v` has fewer than three coordinates. |
| `wrfm:%d: 'e' needs exactly two indices` | `e` has fewer than two indices. |
| `wrfm:%d: unexpected element '%s'` | Body contains an unknown token. |
| `wrfm: empty model file` | File has no magic tokens. |
| `wrfm: missing counts 'vertices <N> edges <M>'` | File ends before both counts are declared. |
| `wrfm: counts mismatch: declared vertices %d edges %d, found %d and %d` | Declared counts differ from parsed counts. |
| `wrfm: edge %d references out-of-range vertex %d` | Edge index is at least the parsed vertex count. |

Implementation: [parser.lua], [wireframe.lua], [validate.lua], [highlight.lua], [init.lua], [plugin/wrfm.lua].

## Constants and bounds

| Constant | Value | Owner |
| --- | --- | --- |
| Minimum Neovim | `0.11` (documented requirement) | [INSTALL.md] |
| Braille cell grid | 2 × 4 dots | [renderer.lua] |
| Braille Unicode range | U+2800–U+28FF | [INSTALL.md] |
| Field-of-view range | 0.1–179.9 degrees | [validate.lua] |
| Auto-fit margin | 2 | [renderer.lua] |
| Near plane | 0.1 depth units | [renderer.lua] |
| Empty-model fallback distance | 8 | [renderer.lua] |
| Float border inset | 2 cells per axis | [float.lua] |

[SPEC.md]: SPEC.md
[INSTALL.md]: INSTALL.md
[DESIGN.md]: DESIGN.md
[wireforge]: https://github.com/Vaishnav-Sabari-Girish/wireforge
[init.lua]: ../lua/wrfm/init.lua
[wireframe.lua]: ../lua/wrfm/wireframe.lua
[float.lua]: ../lua/wrfm/float.lua
[inline.lua]: ../lua/wrfm/inline.lua
[renderer.lua]: ../lua/wrfm/renderer.lua
[parser.lua]: ../lua/wrfm/parser.lua
[highlight.lua]: ../lua/wrfm/highlight.lua
[validate.lua]: ../lua/wrfm/validate.lua
[plugin/wrfm.lua]: ../plugin/wrfm.lua
