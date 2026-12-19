# Linux Dotfiles

A practical Linux desktop setup built around **Hyprland**, **Waybar**, **tofi**, and **Neovim**.

## Stack

| Layer | Tool | Config |
| --- | --- | --- |
| Compositor | Hyprland | [`hyprland.lua`](.config/hypr/hyprland.lua), [`keybindings.lua`](.config/hypr/keybindings.lua) |
| Status bar | Waybar | [`.config/waybar/config`](.config/waybar/config), [`.config/waybar/style.css`](.config/waybar/style.css) |
| Launcher | tofi | [`.config/tofi/config`](.config/tofi/config) |
| Notifications | Dunst | [`.config/dunst/dunstrc`](.config/dunst/dunstrc) |
| Editor | Neovim | [`.config/nvim/`](.config/nvim/) |
| Shells | fish / bash | [`.config/fish/config.fish`](.config/fish/config.fish), [`.bashrc`](.bashrc) |
| File manager | ranger | [`.config/ranger/rc.conf`](.config/ranger/rc.conf) |
| Image viewer | sxiv | [`.config/sxiv/exec/key-handler`](.config/sxiv/exec/key-handler) |
| LaTeX formatting | latexindent | [`.config/latexindent/config.yaml`](.config/latexindent/config.yaml) |

## Scripts

Helper scripts live in [`bin/scripts/`](bin/scripts/):

| Directory | Purpose |
| --- | --- |
| [`hyprland/`](bin/scripts/hyprland/) | Hyprland session and desktop helpers |
| [`tools/`](bin/scripts/tools/) | CLI utilities and automation |
| [`files/`](bin/scripts/files/) | Static script data and resources |
| [`other/`](bin/scripts/other/) | Miscellaneous scripts |

---

Maintained for personal use.

