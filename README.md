# rebar

A tiny native macOS status bar built to sit on top of [spaceman](https://github.com/anomalyco/spaceman).
One process, one TOML file, and a hard budget of **≤ 20 MB** with every module on and two displays.

rebar is AppKit + Core Animation + CoreText, written in Swift 6 with no third-party dependencies.
It has no network access, no telemetry and no helper processes: workspace state, media, power and
system stats are read in-process. The default look follows Anomaly's design laws — a quiet neutral
bar, one sparse accent, calibrated status inks and 4 pt geometry — with `system` and `carbonfox`
presets one line away.

## Screenshots and GIFs

Demo GIFs are planned for the v0.1.0 reveal: workspace switching with the capsule glide, a popup,
and a live config edit. Capture instructions live in [docs/media/README.md](docs/media/README.md).

<!-- Uncomment each line after the corresponding GIF is saved under docs/media/:
![Workspace switching with the capsule glide](docs/media/workspace-glide.gif)
![A popup open under the bar](docs/media/popup.gif)
![Live config editing](docs/media/live-config.gif)
-->

## What it does

- **Spaceman workspaces** from `control.sock` and `workspace-state.json` (file fast path, no polling
  process). Occupied workspaces plus the active one, app icons on the active capsule, floating and
  paused state, and a neutral danger badge for config or spaceman errors.
- **Modules:** `workspaces`, `front_app`, `now_playing`, `clock`, `cpu`, `ram`, `battery`, `wifi`,
  `focus`, `keyboard`, `custom.<id>`, `separator`, `spacer` and `settings`. Empty modules hide
  themselves; no battery or nothing playing just disappears.
- **Interaction:** click and scroll workspaces, hover/pressed capsules, a 0.18 s capsule glide
  (instant with *Reduce motion*), `on_click` actions and a right-click menu.
- **Popups:** clock (month calendar), CPU, RAM and battery details in one non-activating panel.
- **Settings window:** edits the same `config.toml` in place, preserving comments and order.
- **Custom modules:** push text from any script with `rebar set <id> …` and read it with `rebar get`.
- **Rules and privacy mode:** hide modules per power source, display or app; privacy hides
  now-playing, the front-app name, workspace icons and private custom modules.
- **Three built-in themes:** `opencode` (default, Anomaly design), `system` (native macOS menu
  bar) and `carbonfox` (always dark). Every token can be overridden, dark and light.
- **Displays and notch:** one bar per display, per-display active workspace, notch avoidance.
- **Fullscreen:** a display covered by a fullscreen window hides its bar; other displays stay.
- **CLI:** `rebar doctor`, `rebar bench`, `rebar snapshot` (PNG without Screen Recording),
  `rebar service`, `rebar config`, `rebar init`, `rebar reload`.

`SPEC.md` is the source of truth for every behaviour and config key.

## Requirements

- macOS 14 or newer.
- Swift 6 toolchain (Xcode 16 or command-line tools) to build from source.
- [spaceman](https://github.com/anomalyco/spaceman) for workspace state. rebar still runs without
  it (the workspaces module shows one faint dot and reconnects when spaceman appears).
- System Settings → Control Center → *Automatically hide and show the menu bar* → **Always**.
- In spaceman's `config.toml`, leave room for the bar:

  ```toml
  [settings.gaps]
  top = 32   # bar height 28 + 4; must be >= bar height or windows cover the bar
  ```

  `rebar doctor` warns when `gaps.top` is too small.

## Install

### Homebrew (tap)

Once the tap is published, install the formula built from source:

```sh
brew install YOUR_GITHUB_USER/tap/rebar
```

Replace `YOUR_GITHUB_USER` with the GitHub account hosting the tap. The formula runs
`swift build -c release`; no prebuilt binary is downloaded.

### Build from source

```sh
swift build -c release
.build/release/rebar service install
```

To try it without installing a login item, run `.build/release/rebar` and quit with Ctrl-C.

### Login item

`rebar service install` writes `~/Library/LaunchAgents/com.rebar.bar.plist` pointing at the
current `rebar` binary and loads it with `launchctl` (a bare SwiftPM executable is not an app
bundle, so a LaunchAgent is used instead of `SMAppService`).

```sh
rebar service install    # install and start at login
rebar service status     # installed? running?
rebar service uninstall  # stop and remove the LaunchAgent
```

### First run

1. Set the menu bar to always hide (above) and set spaceman `gaps.top = 32`.
2. Optional: create `~/.config/rebar/config.toml` (or run `rebar init` on v0.1 to write a fully
   commented default; rebar works with no file at all).
3. `rebar service install`, then `rebar doctor` to check config, spaceman, gaps, menu bar and
   memory.
4. Stop SketchyBar if you are replacing it: `brew services stop sketchybar`.

## Config tour

Config lives at `~/.config/rebar/config.toml`; set `REBAR_CONFIG` to use another path. `version = 1`
is required, unknown keys are rejected with `line:column`, edits apply live after a 150 ms debounce,
and an invalid edit keeps the last valid config while showing a small error badge at the far right.
`rebar config path`, `rebar config show`, `rebar config check [path]` and `rebar reload` help.

A minimal config — these are also the defaults for the core layout:

```toml
version = 1
theme = "opencode"        # opencode | system | carbonfox | a [themes.<name>] table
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
right  = ["front_app", "cpu", "ram", "keyboard", "focus", "wifi", "battery", "clock", "settings"]

[modules.workspaces]
show      = "occupied"    # occupied (+ active) | all
pinned    = []            # always shown even if empty, e.g. ["1", "2"]
app_icons = "active"      # active | all | none
max_icons = 3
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

### Common module keys

Every module table also accepts `hidden`, `font_weight`, `icon`, `icon_glyph`, `icon_font`,
`icon_color`, `color`, `background`, `font`, `font_size` and `padding_x`. Colours can be a single
`#RRGGBB` / `#RRGGBBAA` or a `{ dark = "…", light = "…" }` pair. See `SPEC.md` §6 for the full key
list, including popups, rules, privacy, custom modules and the settings window.

### Themes

- `opencode` (default): OpenCode v2 neutrals with Anomaly's steel-blue accent ink and status inks.
  Neutral active-workspace capsule with a 1 px rim, 92% bar over the system blur, 1 px hairline.
- `system`: native macOS menu bar proportions (22 pt bar, 18 pt capsule, 12 pt padding) with
  AppKit label opacities and no tint or hairline.
- `carbonfox`: the old SketchyBar look, always dark, JetBrainsMono Nerd Font.

Override any token for a built-in or custom theme; each can be one colour or a dark/light pair:

```toml
[themes.mine]
bar_bg   = "#00000000"
pill_bg  = { dark = "#242424", light = "#fafafa" }
text     = { dark = "#fafafa", light = "#161616" }
accent   = "#3b5cf6"
```

`ContrastTests` checks every built-in text role at ≥ 4.5:1 on its real surface in both modes.

### Useful commands

```sh
rebar --version
rebar config check            # validate the active config
rebar config show             # print the effective config as TOML
rebar snapshot --dark         # render the live bar off-screen to PNG (default ./snapshots)
rebar snapshot --light
rebar doctor                  # config, spaceman socket, gaps.top, auto-hide, memory
rebar bench 60                # sample phys_footprint + CPU% of the running bar
rebar reload                  # force a config reload
```

## Measured numbers

Budgets are hard limits, not goals: **≤ 20 MB** phys_footprint with every module on and two displays,
**≤ 0.1%** average idle CPU, and **0** process spawns in steady state. A build over budget is a bug.

> **Status:** v0.1.0 numbers are pending the final integrated release bench. Do not quote a number
> that is not in this table; fill the table from the release machine with the tag in hand.

| Metric | Budget | Measured on v0.1.0 | How |
| --- | --- | --- | --- |
| Memory (phys_footprint), all modules, 2 displays | ≤ 20 MB steady | _to be measured_ | `rebar bench 600`, cross-checked with `footprint <pid>` / `vmmap --summary` |
| Memory growth over 1 h active use | < 0.5 MB | _to be measured_ | bench while cycling workspaces and music |
| Idle CPU | ≤ 0.1% avg | _to be measured_ | `rebar bench 60` (CPU-time delta ÷ wall time) |
| Spaceman switch → bar update | ≤ 50 ms signal, ≤ 1 s worst | _to be measured_ | timestamped log in debug builds |
| Process spawns in steady state | 0 | _to be measured_ | `rebar bench --spawns` / `eslogger exec` filtered on rebar's pid |
| Cold start to first frame | < 150 ms | _to be measured_ | `os_signpost` |
| Memory with settings window open | ≤ 40 MB, back ≤ 10 s after close | _to be measured_ | `rebar bench --settings` |

**Machine:** _to be recorded with the final bench — chip, memory, macOS version, displays (two
displays; note whether one has a notch), commit/tag._

**Commands used:** run on the final tag from the repository root:

```sh
scripts/check                 # release build, tests, SPEC §6.1 config check, 60 s bench
rebar bench 600               # release memory/CPU window
rebar bench --spawns          # child process count over the window (must be 0)
rebar bench --settings        # settings-window budget (open the window while sampling)
footprint "$(cat ~/Library/Caches/rebar/bar.pid)"
vmmap --summary "$(cat ~/Library/Caches/rebar/bar.pid)"
```

Paste the real machine line, commands and output summary here before publishing v0.1.0.

## Credits and design

rebar's default look and its design rules come from **Anomaly**'s design work: the OpenCode v2
neutral palette, `anomaly-rune-ui`'s steel-blue accent and calibrated status inks, and Anomaly's
design laws (4 pt geometry, neutral ladder, one sparse accent as ink rather than a block, 1 px
hairlines before shadows, quiet role-based type with tabular digits, contrast checked in dark and
light).

rebar is an independent project. It is **not** affiliated with, endorsed by, or official to Anomaly,
OpenCode or spaceman, and it uses none of their logos. spaceman is a separate project by Anomaly and
is only spoken to over its local socket.

Other inspirations: the macOS menu bar's proportions and the SketchyBar setups that came before.
See `LICENSE` (MIT).
