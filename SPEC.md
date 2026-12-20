# rebar — spec v0.1

A tiny native macOS status bar built to sit on top of [spaceman](https://github.com/anomalyco/spaceman).
One process, one TOML file, ≤ 20 MB with everything on.

Status: **agreed design, pre-scaffold.** Anything marked _verify_ is checked in milestone 0 before code depends on it.

---

## 1. Goals

1. **Low memory as a hard rule.** With every module enabled, on 2 displays, RSS/phys_footprint stays **≤ 20 MB**, and idle CPU stays at ~0%. That's roughly what `spaceman-agent` itself uses.
2. **One settings file.** Everything is customized in `config.toml`. No scripts, no plugin folder, no rc file. The config works like spaceman's: `version = 1`, unknown keys are rejected, edits apply live, and a broken edit keeps the last valid config.
3. **Clean by default.** Out of the box it looks like OpenCode/spaceman: monospace text, neutral greys, one accent color, follows light/dark. Every look decision can be overridden from the file.
4. **Spaceman first.** Workspace state comes straight from spaceman. Other window managers can be added later behind an adapter, but v1 ships spaceman only.

## 2. Non-goals (v1)

- Popups/dropdowns (calendar, battery details, …).
- User scripts (`command` module). The config schema leaves room for it later.
- Volume, keyboard layout, Focus/DND modules.
- A settings window. The file is the UI.
- Moving third-party menu bar icons into the bar.
- AeroSpace/yabai adapters. Only the protocol exists in v1.
- Public distribution (signing, notarization, Homebrew cask). v1 is for personal use.

## 3. Decisions log

| # | Topic | Decision |
|---|---|---|
| 1 | Spaceman integration | Talk to `control.sock` directly. No new process per update. Later: ask spaceman upstream for a `subscribe` event stream. |
| 2 | Native menu bar | Set to auto-hide (System Settings). rebar sits at y = 0, and the native menu slides over it on hover, the same as the SketchyBar setup. |
| 3 | Memory budget | ≤ 20 MB, fully configured, 2 displays. Measured, not estimated (§10). |
| 4 | Stack | Swift 6 + AppKit + Core Animation/CoreText. **No SwiftUI** (adds ~10–20 MB). No web views. No embedded scripting language. |
| 5 | Extensibility | Built-in modules only for v1. |
| 6 | Modules v1 | workspaces, front_app, now_playing, clock, cpu, ram, battery, wifi, separator, spacer |
| 7 | Mouse | Off by default. Optional `click = "switch"` and `scroll = true` on workspaces. |
| 8 | Look | Default theme `opencode` (real tokens from anomalyco/rune, §7). `carbonfox` preset kept from the old SketchyBar config. Everything can be overridden. |
| 9 | Displays | One bar per display. Option `displays = "main"`. |
| 10 | Audience | Personal first, public later. |
| 11 | Window gap | Set spaceman `[settings.gaps] top = bar.height + 8` by hand in dotfiles. `rebar doctor` warns if it doesn't match. rebar never writes spaceman's config. |
| 12 | Workspaces default | Show occupied workspaces + the active one, with app icons. |
| 13 | Wi-Fi | Connected/offline + signal strength only. No SSID, so no Location permission. |
| 14 | Icons | SF Symbols by default. Any module can use a different symbol, or a font glyph (e.g. Nerd Font) instead. |
| 15 | Front app | App name (+ icon) only. Window title is not in v1, so no Accessibility permission is needed. |
| 16 | WM adapters | `WorkspaceProvider` protocol. Spaceman is the only implementation in v1. |
| 17 | Config location | `~/.config/rebar/config.toml`. `REBAR_CONFIG` overrides the path. |
| 18 | Name | **rebar.** Note: `rebar`/`rebar3` is also the Erlang build tool. Fine for personal use. Revisit the CLI name before public release. |

## 4. Architecture

```
                    ┌──────────────── rebar (single process) ────────────────┐
 spaceman ──sock──▶ │ SpacemanProvider ─┐                                   │
 NSWorkspace ─────▶ │ AppSource ────────┤                                   │
 Distributed notif ▶│ MediaSource ──────┤──▶ Store (immutable state) ──▶ BarRenderer ×N displays
 IOKit power ─────▶ │ PowerSource ──────┤        ▲  diff → dirty modules   (1 borderless NSPanel each,
 Mach host stats ─▶ │ SystemSource ─────┤        │                          CALayer tree, text cached)
 NWPath/CoreWLAN ─▶ │ NetSource ────────┘    ConfigStore ◀── FSEvents on config.toml
                    └────────────────────────────────────────────────────────┘
```

Rules that keep memory low:
- **Event-driven first.** Timers are only used where macOS offers no notification (CPU, RAM, spaceman fallback). All timers share **one** `DispatchSourceTimer` ticker with generous leeway so the CPU can sleep between ticks. The ticker stops while displays sleep and when no module needs it.
- **Redraw only what changed.** Each module renders into its own `CALayer`. A state change marks only that module dirty. Text lines and app icons are cached, keyed by (string, font, color).
- **No new processes, ever.** No `osascript`, `pmset`, `iostat` or `spaceman ctl` per update. Everything uses in-process APIs.
- **Small images.** App icons are rendered once at the needed pixel size (e.g. 32 px for 16 pt @2x). Only that bitmap is kept; the full `NSImage` is dropped. The cache is LRU with a cap of 32 icons.
- **Lean binary.** Use Foundation/AppKit only plus one tiny TOML parser (vendored, or a ~1k-line hand-written one). No other third-party dependencies.

### 4.1 Data sources

| Module | Source | Update trigger |
|---|---|---|
| workspaces | SpacemanProvider (§5) | socket/file signal + app activation; 1 s safety poll over the socket |
| front_app | `NSWorkspace.didActivateApplicationNotification` | event |
| now_playing | `DistributedNotificationCenter`: `com.spotify.client.PlaybackStateChanged`, `com.apple.Music.playerInfo` (payload already has artist/title/state) | event |
| clock | ticker aligned to the next minute (or second if the format has seconds) | timer |
| cpu | `host_processor_info` deltas | timer (default 5 s) |
| ram | `host_statistics64` (memory pressure / used %) | timer (default 5 s) |
| battery | `IOPSNotificationCreateRunLoopSource` | event |
| wifi | `NWPathMonitor` (up/down) + `CWWiFiClient` RSSI _verify: RSSI is readable without Location_ | event + RSSI check every 30 s while connected |
| all | `NSWorkspace.didWakeNotification`, `NSApplication.didChangeScreenParametersNotification`, appearance change | event → full refresh |

### 4.2 Windows

- One `NSPanel` per display: borderless, non-activating, `canJoinAllSpaces` + `stationary`, never takes focus. Mouse events are ignored unless a mouse feature is enabled. Level is just above normal windows, below the auto-hidden native menu bar.
- Notch-aware: on displays with a notch, the center section moves out of the notch area automatically (option `notch = "avoid" | "ignore"`).

## 5. Spaceman adapter

```swift
protocol WorkspaceProvider {
    var isAvailable: Bool { get }
    func snapshot() async throws -> WorkspaceSnapshot   // displays → active ws, ws → [app], paused?
    func switchTo(_ ws: WorkspaceID) async throws
    func step(_ dir: Direction) async throws             // next / prev
    var changes: AsyncStream<Void> { get }               // "something may have changed"
}
```

`SpacemanProvider`:
- **Reading state:** sends the same request `spaceman ctl debug` sends, over `~/Library/Application Support/Spaceman/control.sock`. That reply already includes the active workspace for each display, plus every tile and float with its workspace and pid. _Verify:_ the wire format. The protocol is undocumented, so milestone 0 reads the MIT source to learn it. **Fallback** if the protocol proves unstable: run `spaceman ctl debug` only when a change is signaled, never on a timer, and debounce it to 100 ms.
- **Change signals,** cheapest first:
  1. FSEvents/`DispatchSource` on `workspace-state.json` in spaceman's support dir. _Verify:_ that it's written on every workspace switch.
  2. App activation/launch/terminate from NSWorkspace.
  3. A 1 s safety poll over the socket (no new process). It stops while displays sleep.
- **Actions:** `switch` / `next` / `prev` use the socket requests behind `spaceman ctl switch …`.
- **States:** _not running_ → the module shows one faint dot and the rest of the bar works normally. _Paused_ (`mode` ≠ automatic) → pills render dimmed. _busy_ → ignored.
- Workspace IDs: `1`–`10` and `A`–`Z`, as strings.
- `per_display_workspaces = false` (your current setting): every bar shows the same set of workspaces, and each highlights the workspace active on its own display.

## 6. Config

Path: `~/.config/rebar/config.toml` (or `$REBAR_CONFIG`). If the file is missing, defaults are used. Rules copied from spaceman:
- `version = 1` is required. Unknown keys are an error, reported with line and column.
- Live reload on save (FSEvents, 150 ms debounce). If the new file is invalid, the error is logged, a small error badge shows at the bar's far right, and the last valid config stays live.
- `rebar config check [path]` validates and exits non-zero on error.

### 6.1 Full example (this is also the default)

```toml
version = 1

theme = "opencode"        # opencode | carbonfox | <name of a [themes.<name>] table>
appearance = "auto"       # auto | dark | light

[bar]
height   = 36
displays = "all"          # all | main
style    = "pills"        # pills | solid | none   (solid = one full-width background)
padding  = 8              # left/right inset of the whole bar
gap      = 4              # space between pills
notch    = "avoid"        # avoid | ignore
font      = "SF Mono"
font_size = 13
font_weight = "medium"    # regular | medium | semibold | bold
icon_size = 13

[pill]
height    = 24
radius    = 6
padding_x = 8
border    = false

# Order is left-to-right as drawn. A nested array = several modules sharing one pill.
[layout]
left   = ["workspaces", "separator", "now_playing"]
center = ["front_app"]
right  = ["wifi", "battery", ["cpu", "ram"], "clock"]

[modules.workspaces]
show      = "occupied"    # occupied (+ active) | all
pinned    = []            # always shown even if empty, e.g. ["1","2","3","4","5"]
app_icons = true
max_icons = 3
label     = "id"          # id | none
click     = "none"        # none | switch
scroll    = false         # scroll wheel → next/prev

[modules.front_app]
icon      = true          # app icon before the name
max_chars = 40

[modules.now_playing]
sources   = ["spotify", "music"]
format    = "{artist} – {title}"
max_chars = 35
hide_when_paused = true
icon      = "music.note"

[modules.clock]
format = "%d/%m %H:%M"    # strftime
icon   = "calendar"

[modules.cpu]
format   = "CPU {value}%"
interval = 5

[modules.ram]
format   = "RAM {value}%"
interval = 5

[modules.battery]
format        = "{percent}%"
low_threshold = 20        # below this → warning color

[modules.wifi]
show = "icon"             # icon | icon+label   (label = "online"/"offline")

[modules.separator]
glyph = "│"
```

### 6.2 Common per-module keys

Every module table also accepts these. Omitted keys inherit from the theme:
`hidden`, `icon` (SF Symbol name), `icon_glyph` (literal glyph + `icon_font`, e.g. a Nerd Font), `icon_color`, `color`, `background`, `font`, `font_size`, `padding_x`.

### 6.3 Themes

`[themes.<name>]` defines or overrides a theme. Every key is optional and falls back to `opencode`. Each color can be one value or a `{ dark = "...", light = "..." }` pair.

```toml
[themes.mine]
bar_bg   = "#00000000"
pill_bg  = { dark = "#242424", light = "#fafafa" }
text     = { dark = "#fafafa", light = "#161616" }
accent   = "#3b5cf6"
```

## 7. Built-in themes

### `opencode` (default)
Tokens copied verbatim from `anomalyco/rune` → `themes/opencode/assets/theme.json` (v2 keys).

| rebar role | rune token | dark | light |
|---|---|---|---|
| `bar_bg` | — | `#00000000` | `#00000000` |
| `pill_bg` | v2-background-bg-layer-01 | `#242424` | `#fafafa` |
| `pill_bg_hover` | v2-background-bg-layer-02 | `#2e2e2e` | `#f2f2f2` |
| `pill_border` | v2-border-border-base | `#ffffff1a` | `#0000001a` |
| `text` | v2-text-text-base | `#fafafa` | `#161616` |
| `text_muted` | v2-text-text-muted | `#aeaeae` | `#5c5c5c` |
| `text_faint` | v2-text-text-faint | `#808080` | `#808080` |
| `accent` (active workspace bg) | v2-background-bg-accent | `#3b5cf6` | `#3b5cf6` |
| `accent_text` | v2-text-text-accent | `#a2bcff` | `#3b5cf6` |
| `on_accent` (text on accent) | — | `#fafafa` | `#ffffff` |
| `success` | v2-state-fg-success | `#6bd586` | `#198b43` |
| `warning` | v2-state-fg-warning | `#f2cf76` | `#cb9f34` |
| `danger` | v2-state-fg-danger | `#f17471` | `#b82d35` |

Design rules borrowed from spaceman's design-system doc: 4 pt spacing grid; radii 4/6/8 with `R_inner = R_outer − inset`; text sizes 13/12/11 only; **one accent per screen** (only the active workspace uses it); tabular numbers (`tnum`) for every changing number so pills don't jitter.

### `carbonfox` (your SketchyBar look)
`bar_bg #161616ee`, `pill_bg #282828`, `text #f2f4f8`, `text_muted #484848`, `accent #78a9ff`, `on_accent #161616`, `danger #ee5396`, `success #25be6a`. The font is `JetBrainsMono Nerd Font` bold 13, radius 5, and `style = "solid"`.

## 8. CLI

The same binary runs the bar and the commands.

```
rebar                     run the bar (what the login item starts)
rebar config path|show|check [path]
rebar reload              force config reload
rebar doctor              checks: spaceman running? socket reachable? gaps.top ≥ bar height?
                          menu bar auto-hide on? config valid? current memory footprint
rebar service install|uninstall|status    login item via SMAppService / LaunchAgent
rebar bench [seconds]     sample phys_footprint + CPU% of the running bar, print min/avg/max
```

## 9. Setup (your machine)

1. System Settings → Control Center → *Automatically hide and show the menu bar* → Always.
2. In `~/dotfiles/spaceman/config.toml`:
   ```toml
   [settings.gaps]
   top = 44   # rebar height 36 + 8
   ```
3. Write `~/dotfiles/rebar/config.toml`, symlinked to `~/.config/rebar/config.toml`.
4. `rebar service install`, then quit SketchyBar (`brew services stop sketchybar`).

## 10. Performance budget and measurement

| Metric | Budget | How |
|---|---|---|
| Memory (phys_footprint) | **≤ 20 MB** steady, all modules, 2 displays | `rebar bench 600`, cross-checked with `footprint rebar` / `vmmap --summary` |
| Memory growth | < 0.5 MB over 1 h of active use | bench while cycling workspaces + music changes |
| Idle CPU | ≤ 0.1% avg | `rebar bench`, Activity Monitor energy column |
| Spaceman switch → bar update | ≤ 50 ms (file/socket signal), ≤ 1 s worst case (poll) | timestamped log in debug builds |
| Process spawns | **0** in steady state | `sudo eslogger exec` / `execsnoop` filter on rebar's pid |
| Cold start | < 150 ms to first frame | os_signpost |

A build that goes over a budget is a bug, not a trade-off.

## 11. Failure behaviour

| Situation | Bar does |
|---|---|
| Spaceman not installed / not running | workspaces = one faint dot; reconnects automatically every 5 s |
| Spaceman paused | workspace pills dimmed |
| Socket protocol mismatch (spaceman update) | log once, switch to the `spaceman ctl debug` fallback, `doctor` reports it |
| Invalid config edit | keep last valid config, show error badge, log line:col |
| Display connected/removed | create/destroy that display's bar |
| Nothing playing / no battery (desktop Mac) | module hides itself |

## 12. Milestones

0. **Verify** (no product code yet): learn the socket wire format from spaceman's source; confirm `workspace-state.json` changes on switch; confirm CWWiFiClient RSSI without Location; measure an empty AppKit panel's footprint to know the starting baseline.
1. **Skeleton:** SwiftPM project, one panel per display, config loading/validation/live reload, `opencode` theme, clock module. Budget check.
2. **Spaceman:** provider, workspaces module with app icons, front_app.
3. **The rest:** now_playing, cpu, ram, battery, wifi, separator/spacer, carbonfox preset.
4. **Daily-drivable:** `doctor`, `service`, `bench`, notch handling, failure states. Replace SketchyBar.
5. **Later:** `subscribe` request filed upstream with spaceman, mouse features polish, `command` module, popups, AeroSpace adapter, signing + Homebrew cask, final name check.

## 13. Open questions

- Is a native auto-hide menu bar over rebar acceptable when it slides down? (It covers rebar while it's shown. That was the same with SketchyBar.)
- Should `now_playing` also support browsers? (No reliable public API since macOS 15.4. Assumed **no**.)
