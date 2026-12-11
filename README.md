# Spaces

macOS-style desktops for [Omarchy](https://omarchy.org/), as an Omarchy shell plugin (`gmodarelli.spaces`).

- **Sliding desktop switch.** The whole desktop (wallpaper and windows) slides out and the next one slides in from the side, with a dark gap between them, like on a Mac. Super + number, Super + Tab, Super + Shift + Tab, Super + Ctrl + Tab and Ctrl + Super + Left/Right all slide; pressing again while it slides keeps the same strip going to the new destination. Three fingers sideways drag the desktop under your fingers and commit past halfway or on a flick. Hyprland switches as soon as the destination is decided, under the sliding strip, so the bar follows each destination instead of waiting for the slide to end.
- **Mission Control.** Ctrl + Super + Up, or three fingers up, spreads the windows of the current desktop from where they are on screen into a grid of cards. Three fingers down closes it following the fingers. Alt + Tab and Alt + Shift + Tab open the same grid from the keyboard and focus the chosen window when Alt is released; Alt + ` cycles one window at a time.
- **Desktops bar.** At the top of Mission Control. It grows into live thumbnails when the pointer reaches the top edge, on a second swipe up, while dragging a window, or when opened with Ctrl + Super + Up.
  - Click a desktop to go there: it grows from its thumbnail until it fills the screen, like on a Mac.
  - Drag a window onto a desktop to move it there; the other cards close the gap while you drag.
  - **+** adds a desktop, which slides in from the right; **x** removes one: it sinks into the screen and the others slide over its place (its windows move to its neighbour).
  - Up to 16 desktops with a single monitor. The thumbnails shrink as desktops are added, so all of them always fit.
  - Drag a desktop to reorder it; double-click its name to rename it.
- **Desktops in the Omarchy bar.** A bar widget (`gmodarelli.spaces`) in place of Omarchy's Workspaces: the same look, numbered 1-16 in a single row.
- **Switching with Mission Control open.** The keyboard shortcuts and the sideways swipe change desktop without closing it: the windows of the old desktop slide out and the new ones slide in.

It assumes Omarchy's per-monitor workspaces and Hyprland's Lua configuration. Omarchy gives every monitor ten workspace numbers (1-10, 11-20, ...); with a single monitor Spaces lets it use the next six too, so it can have 16 desktops. With several monitors each keeps ten, since the next numbers belong to the next monitor; plugging one in later moves desktops 11-16 onto it.

## Install

```bash
omarchy plugin add https://github.com/guidomodarelli/omarchy-spaces.git --enable --yes
```

Then load its Hyprland side from `~/.config/hypr/bindings.lua`, after Omarchy's bindings:

```lua
dofile(os.getenv("HOME") .. "/.config/omarchy/plugins/gmodarelli.spaces/hypr/spaces.lua")
```

and reload Hyprland with `hyprctl reload`. To show the desktops widget in the bar instead of Omarchy's:

```bash
omarchy bar put gmodarelli.spaces --after omarchy.workspaces
omarchy plugin disable omarchy.workspaces
```

It replaces these Omarchy defaults:

| Keys / gesture | Omarchy default | With Spaces |
|---|---|---|
| Alt + Tab, Alt + Shift + Tab | Next / previous window | Mission Control grid; Alt + Escape and Alt + Shift + Escape keep the old behaviour |
| Ctrl + Super + Left/Right | Grouped window focus | Previous / next desktop; grouped window focus moves to Ctrl + Super + Alt + Left/Right |
| Three fingers up | Quake console | Mission Control (the console stays on Super + `) |
| Three fingers down | Omarchy menu | Closes Mission Control when open; otherwise still the menu |

### Optional: touchpad helper

libinput sometimes reads a fast three-finger sideways swipe as a pinch, and Hyprland never sees it as a swipe. The helper in `extras/touchpad-pinch/` reads those from the touchpad and forwards them, so no swipe is lost. Hyprland starts it on its own; it needs read access to the touchpad, granted by a udev rule that applies only to touchpads and only for the active session:

```bash
~/.config/omarchy/plugins/gmodarelli.spaces/extras/touchpad-pinch/install-udev-rule.sh
hyprctl reload
```

## State

Added desktops and their names are kept in `${XDG_STATE_HOME:-~/.local/state}/omarchy-spaces/`.

## Development

```bash
tests/run.sh
omarchy plugin validate .
```

Saving a file reloads the plugin in the running shell. `omarchy-shell gmodarelli.spaces status` and `omarchy-shell gmodarelli.spaces.slide status` print the current state.

## License

MIT
