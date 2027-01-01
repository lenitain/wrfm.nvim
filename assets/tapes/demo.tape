# Records the README demo GIF with VHS (https://github.com/charmbracelet/vhs).
# Run from the repository root:
#
#   vhs assets/tapes/demo.tape
#
# The recording runs your own Neovim configuration and loads this checkout's
# plugin on top of it. Colors mirror the Gruvbox Material Dark Medium palette
# of the author's foot terminal; FontFamily is its Intel One Mono plus the
# CJK and Nerd font fallbacks.

Output assets/wrfm.nvim.gif

Set Shell "bash"
Set FontFamily "Intel One Mono, Sarasa Mono SC, MesloLGS Nerd Font Mono"
Set FontSize 20
Set Width 1440
Set Height 900
Set Padding 12
Set Framerate 30
Set TypingSpeed 60ms
Set Theme { "name": "Gruvbox Material Dark", "background": "#282828", "foreground": "#D4BE98", "cursor": "#282828", "selectionBackground": "#45403d", "black": "#5A524C", "red": "#EA6962", "green": "#A9B665", "yellow": "#D8A657", "blue": "#7DAEA3", "purple": "#D3869B", "cyan": "#89B482", "white": "#D4BE98", "brightBlack": "#5a524c", "brightRed": "#ea6962", "brightGreen": "#a9b665", "brightYellow": "#d8a657", "brightBlue": "#7daea3", "brightPurple": "#d3869b", "brightCyan": "#89b482", "brightWhite": "#d4be98" }

Hide
Type@25ms `nvim -c 'lua vim.opt.rtp:append(vim.fn.getcwd()); dofile("plugin/wrfm.lua")' -c 'lua dofile("assets/tapes/demo.lua")'`
Sleep 100ms
Enter
Show
Sleep 1500ms

# Floating viewer: :Wrfm opens a bordered float around the spinning model.
Type ":Wrfm assets/wrfm_files/utah-teapot.wrfm"
Enter
Sleep 3500ms

Type ":WrfmClear"
Enter
Sleep 800ms

# Inline display: virtual lines are inserted below the buffer text.
Type ":lua DemoInline()"
Enter
Sleep 3500ms

Hide
Type ":qa!"
Enter
Sleep 300ms
