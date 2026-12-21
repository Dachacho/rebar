# rebar for Spaceman

**A tiny native macOS bar that shows which apps live in which [spaceman](https://github.com/anomalyco/spaceman) workspace.**

![Switching workspaces: the numbers stay put and only the highlight moves](docs/media/workspaces.gif)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/media/bar-dark.png">
  <img alt="The bar: workspaces with app icons on the left; CPU, RAM, battery and clock on the right" src="docs/media/bar-light.png">
</picture>

- **A map, not a list.** Every workspace in use shows its app icons, and the numbers never move when you switch.
- **Tiny.** About 13 MB of memory and 0.05% CPU when idle. One process, one config file.
- **Private.** No network access, no telemetry, no third-party code.

> **Status:** a personal project, shared as is. It works, but I'm not actively developing it.
> Fork it, take parts of it, do what you like.

## What's in it

- Workspaces: click or scroll to switch, up to three app icons each
- Front app, Spotify and Apple Music, clock, CPU, RAM, battery, Wi-Fi and Focus
- Popups for the calendar, CPU, RAM and battery
- A settings window that edits the config file and keeps your comments
- Two themes, `opencode` and `system`, in dark and light, with every color changeable
- Your own modules, updated from any script with `rebar set`
- Privacy mode, and rules that hide things by app, display or power source
- Multiple displays, the notch and fullscreen are handled

## Install

You need macOS 14 or newer and Swift 6 (Xcode 16 or its command-line tools).

```sh
git clone https://github.com/Dachacho/rebar.git
cd rebar
swift build -c release
.build/release/rebar
```

That runs it until you press Ctrl-C. Two settings make room for it:

1. In spaceman's `config.toml`, set `top = 32` under `[settings.gaps]`.
2. In System Settings → Control Center, set *Automatically hide and show the menu bar* to **Always**.
   Apple's menus still appear when you move the pointer to the top edge.

To start it at login, keep the folder where it is and run:

```sh
.build/release/rebar service install
.build/release/rebar doctor            # checks your setup
```

**Going back:** run `.build/release/rebar service uninstall`, set the menu bar option to **Never**, and restore
your old `top` gap. rebar never edits spaceman's config or your system settings.

## Configure

rebar works with no config file. `rebar init` writes a commented one to `~/.config/rebar/config.toml`.
Changes apply as you save, and a mistake keeps the last working version.

<details>
<summary>All the main settings and their defaults</summary>

These are the defaults, so you only need the lines you want to change:

```toml
version = 1
theme = "opencode"        # opencode | system | a [themes.<name>] table
appearance = "auto"       # auto | dark | light

[bar]
height   = 28             # spaceman gaps.top should be >= height (suggested height + 4)
displays = "all"          # all | main
style    = "solid"        # solid (one bar + hairline) | pills (a box per module) | none
padding  = 16             # left/right inset of the whole bar
gap      = 16             # space between modules (4 pt grid)
notch    = "avoid"        # avoid | ignore
font     = "system"       # system (SF Pro, tabular digits) | SF Mono | installed font name
font_size = 13
font_weight = "regular"   # regular | medium | semibold | bold
icon_size = 16
blur     = true           # system blur behind a solid bar

[pill]                    # boxes for style = "pills" and the active-workspace capsule
height    = 22
radius    = 6
padding_x = 0
border    = false

[layout]                  # left-to-right as drawn; a nested array shares one pill
left   = ["workspaces", "now_playing"]
center = []
right  = ["front_app", "cpu", "ram", "focus", "wifi", "battery", "clock", "settings"]

[modules.workspaces]
show      = "occupied"    # occupied (+ active) | all
pinned    = []            # always shown even if empty, e.g. ["1", "2"]
app_icons = "all"         # all | active | none
max_icons = 3             # most app icons per workspace
label     = "id"          # id | none
click     = "switch"      # none | switch
scroll    = true          # wheel → next/prev

[modules.front_app]
icon      = false
max_chars = 40

[modules.now_playing]
sources   = ["spotify", "music"]
format    = "{artist} – {title}"
max_chars = 35
hide_when_paused = true
icon      = "music.note"

[modules.clock]
format = "%H:%M"          # strftime, drawn in `text`
date   = "%a %d"          # drawn first in `text_muted`; "" hides it

[modules.cpu]
format   = "CPU {value}%"
interval = 10

[modules.ram]
format   = "RAM {value}%"
interval = 10

[modules.battery]
format        = "{percent}%"
low_threshold = 20

[modules.wifi]
show = "icon"             # icon | icon+label   (online/offline)
```

#### Common module keys

Every module table also accepts `hidden`, `font_weight`, `icon`, `icon_glyph`, `icon_font`,
`icon_color`, `color`, `background`, `font`, `font_size` and `padding_x`. Colours can be a single
`#RRGGBB` / `#RRGGBBAA` or a `{ dark = "…", light = "…" }` pair. See `SPEC.md` §6 for the full key
list, including popups, rules, privacy, custom modules and the settings window.

[`SPEC.md`](SPEC.md) §6 lists every key.

</details>

Make your own theme by overriding any color, as one value or a dark/light pair:

```toml
theme = "mine"

[themes.mine]
text   = { dark = "#fafafa", light = "#161616" }
accent = "#3b5cf6"
```

## Commands

From the build these are `.build/release/rebar …`.

```sh
rebar doctor           # check config, spaceman and menu bar setup
rebar config check     # validate the config
rebar snapshot --dark  # draw the bar to a PNG, no screen recording needed
rebar bench 60         # measure memory and CPU of the running bar
rebar set <id> …       # update a custom module
```

## How small is it?

| | Limit | Measured |
| --- | --- | --- |
| Memory, all modules, two displays | 20 MB | 13.0 MB |
| Idle CPU, average over 60 s | 0.1% | 0.05% |
| Processes started while running | 0 | 0 |

Measured with `rebar bench` on an M1 with 8 GB, macOS 15. Written in Swift 6 with AppKit, Core Animation and
CoreText. `scripts/check` builds, runs the tests and fails if the bar goes over the limits.
[`SPEC.md`](SPEC.md) explains how everything works and why.

## Credits

The default look follows [Anomaly](https://github.com/anomalyco)'s design work on OpenCode and spaceman. rebar is
independent: it is not affiliated with or endorsed by Anomaly, and it has nothing to do with the Erlang build tool
of the same name.

[MIT](LICENSE)
