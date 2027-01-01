# Records the README demo GIF with VHS (https://github.com/charmbracelet/vhs).
# Run from the repository root:
#
#   vhs assets/tapes/demo.tape
#
# The recording runs your own Neovim configuration and loads this checkout's
# plugin on top of it. Colors mirror the Gruvbox Material Dark Medium palette
# of the author's foot terminal; FontFamily is its Intel One Mono plus the
# CJK and Nerd font fallbacks. The theme cursor is the background colour so
# the recording shows no cursor block.

Output assets/wrfm.nvim.gif

Set Shell "bash"
Set FontFamily "Intel One Mono, Sarasa Mono SC, MesloLGS Nerd Font Mono"
Set FontSize 18
Set Width 1920
Set Height 1080
Set Padding 16
Set Framerate 30
Set TypingSpeed 100ms
Set Theme { "name": "Gruvbox Material Dark", "background": "#282828", "foreground": "#D4BE98", "cursor": "#282828", "selectionBackground": "#45403d", "black": "#5A524C", "red": "#EA6962", "green": "#A9B665", "yellow": "#D8A657", "blue": "#7DAEA3", "purple": "#D3869B", "cyan": "#89B482", "white": "#D4BE98", "brightBlack": "#5a524c", "brightRed": "#ea6962", "brightGreen": "#a9b665", "brightYellow": "#d8a657", "brightBlue": "#7daea3", "brightPurple": "#d3869b", "brightCyan": "#89b482", "brightWhite": "#d4be98" }

Hide
Type@25ms `nvim -c 'lua vim.opt.rtp:append(vim.fn.getcwd()); dofile("plugin/wrfm.lua")' -c 'lua dofile("assets/tapes/dashboard.lua")'`
Sleep 100ms
Enter
Show
Sleep 4000ms

# Floating window viewer.
Type@75ms ":Wrfm assets/wrfm_files/utah-teapot.wrfm"
Enter
Sleep 4500ms

Type@75ms ":WrfmClear"
Enter
Sleep 900ms

# Open the model source and show the inline preview.
Type@75ms ":edit assets/wrfm_files/utah-teapot.wrfm"
Enter
Sleep 1200ms

Type@75ms ":WrfmHere"
Enter
Sleep 4500ms

Type@75ms ":WrfmDetach"
Enter
Sleep 900ms

Hide
Type@75ms ":qa!"
Enter
Sleep 400ms
