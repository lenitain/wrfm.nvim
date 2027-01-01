# wrfm.nvim

Braille wireframe viewer for Neovim. `wrfm.nvim` renders [.wrfm] 3D models as Unicode braille text in floating windows, bound buffers, and in-buffer previews, with live hot reload and auto-spin.

![wrfm.nvim showing its teapot dashboard logo, floating viewer and inline preview](assets/wrfm.nvim.gif)

Braille output is plain Unicode text, so views render over SSH, tmux, and tty without image protocols or terminal passthrough. The renderer is pure Lua with no runtime dependency beyond Neovim.

The [wireforge] project owns the [.wrfm] format and model tooling. [wrfm-skill] teaches coding agents to create, fix, and review `.wrfm` models.

## Quick start

Neovim 0.11 or newer and a terminal font covering the Unicode Braille Patterns block (U+2800–U+28FF) are required. [INSTALL.md] covers package managers, manual installation, first-run verification, upgrades, removal, package layout, development, and troubleshooting.

```lua
-- lazy.nvim
{ "lenitain/wrfm.nvim", opts = {} }
```

`setup()` is optional; every option has a default. Open a model in a floating viewer, list live viewers, and close them:

```vim
:Wrfm path/to/model.wrfm
:WrfmList
:WrfmClear
```

Open a `.wrfm` buffer and attach an inline preview at the cursor, or detach it:

```vim
:WrfmHere
:WrfmDetach
```

An inline preview requires rendering to be enabled and a placement to be named (`at = "cursor"` or a fixed `{ line, col }`). [SPEC.md] covers placement, overlay and popup modes, compositing, hot reload, animation, and how configuration changes behavior.

## Status

The current release is 0.0.2 (2026-10-07). `wrfm.nvim` targets Neovim 0.11 and newer; the API is pre-1.0, and breaking changes are recorded in [CHANGELOG.md].

## Documentation

- [SPEC.md] — user-visible behavior: view forms, inline preview, commands, hot reload, animation, highlight, configuration effects, failure behavior
- [INSTALL.md] — installation, first-run verification, upgrade from 0.0.1, uninstall, package layout, development workflow, troubleshooting
- [DESIGN.md] — module ownership, render and watch pipelines, model lifecycle, failure mapping, design decisions, known limits
- [PROTOCOL.md] — current-state field reference: `.wrfm` grammar, configuration fields, model options, Lua API, commands, diagnostics formats, messages
- [CHANGELOG.md] — version history

## License

MIT. See [LICENSE].

[.wrfm]: https://github.com/Vaishnav-Sabari-Girish/wireforge/tree/main/crates/wrfm
[wireforge]: https://github.com/Vaishnav-Sabari-Girish/wireforge
[wrfm-skill]: https://github.com/lenitain/wrfm-skill
[INSTALL.md]: docs/INSTALL.md
[SPEC.md]: docs/SPEC.md
[DESIGN.md]: docs/DESIGN.md
[PROTOCOL.md]: docs/PROTOCOL.md
[CHANGELOG.md]: docs/CHANGELOG.md
[LICENSE]: LICENSE
