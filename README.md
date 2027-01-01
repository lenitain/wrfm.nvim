# wrfm.nvim

Braille wireframe display for Neovim. `wrfm.nvim` renders [.wrfm] 3D models as spinning Unicode braille art in floating windows, inside any window, or inline in buffers. Braille output is plain UTF-8 text, so it renders over SSH, tmux, and tty without image protocols or terminal passthrough; the runtime is pure Lua with no dependency beyond Neovim.

![wrfm.nvim showing a floating teapot wireframe and an inline teapot in a buffer](assets/wrfm.nvim.gif)

The [wireforge] project owns the `.wrfm` format and model tooling.

## Requirements

Neovim 0.11 or newer and a terminal font covering the Unicode Braille Patterns block (U+2800–U+28FF). See [INSTALL.md] for installation and troubleshooting.

## Install

```lua
-- lazy.nvim
{ "lenitain/wrfm.nvim", opts = {} }
```

`setup()` is optional; every option has a default. Package managers, manual installation, verification, and troubleshooting live in [INSTALL.md].

## Quick start

Open a model in a bordered floating viewer, then clear it:

```vim
:Wrfm path/to/model.wrfm
:WrfmClear
```

From Lua, place a model in the editor grid, in a specific window, or inline in a buffer:

```lua
local wrfm = require("wrfm")
local wireframe = wrfm.from_file("path/to/model.wrfm", { width = 44, height = 18 })
wireframe:render() -- centered float; pass `window = win` to anchor inside a window
wireframe:clear()

local buf = vim.api.nvim_get_current_buf()
wrfm.from_file("path/to/model.wrfm", { buffer = buf, width = 40, height = 12 }):render()
```

`frame()` returns raw braille lines for host-owned UIs. Placement rules and configuration effects live in [SPEC.md].

## Status

Pre-1.0; the API can change between releases. The current display-only rewrite is recorded under Unreleased in [CHANGELOG.md].

## Documentation

- [SPEC.md] — user-visible behavior: placement, animation, appearance, lifecycle, configuration effects, limits
- [INSTALL.md] — install, configuration, verification, upgrade, uninstall, development, troubleshooting
- [DESIGN.md] — module ownership, display flow, target lifecycle, failure mapping, design decisions
- [PROTOCOL.md] — `.wrfm` grammar, configuration and option fields, Lua API, commands, message templates, bounds
- [CHANGELOG.md] — version history

## License

MIT. See [LICENSE].

[.wrfm]: https://github.com/Vaishnav-Sabari-Girish/wireforge/tree/main/crates/wrfm
[wireforge]: https://github.com/Vaishnav-Sabari-Girish/wireforge
[SPEC.md]: docs/SPEC.md
[INSTALL.md]: docs/INSTALL.md
[DESIGN.md]: docs/DESIGN.md
[PROTOCOL.md]: docs/PROTOCOL.md
[CHANGELOG.md]: docs/CHANGELOG.md
[LICENSE]: LICENSE
