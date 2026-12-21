# rebar — spec v0.1

A tiny native macOS status bar built to sit on top of [spaceman](https://github.com/anomalyco/spaceman).
One process, one TOML file, ≤ 20 MB with everything on.

Status: **MVP implemented (milestones 0–4 core).** The milestone 0 _verify_ items were checked against spaceman 0.3.11 and the rune theme; settled details are recorded in §3 and the sections they affect.

---

## 1. Goals

1. **Low memory as a hard rule.** With every module enabled, on 2 displays, RSS/phys_footprint stays **≤ 20 MB**, and idle CPU stays at ~0%. That's roughly what `spaceman-agent` itself uses.
2. **One settings file.** Everything is customized in `config.toml`. No scripts, no plugin folder, no rc file. The config works like spaceman's: `version = 1`, unknown keys are rejected, edits apply live, and a broken edit keeps the last valid config.
3. **Clean by default.** Out of the box it follows Anomaly's design laws (`docs/research/anomaly-design.md`): OpenCode neutrals, one sparse accent, 4 pt geometry, quiet system type, calibrated status colour, tested contrast, light and dark. `system` (native macOS) and `carbonfox` are one line away. Every look decision can be overridden from the file.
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
| 8 | Look | Default theme `opencode` (decision 31, Anomaly design); `system` (native macOS) and `carbonfox` (old SketchyBar config) are presets. Everything can be overridden. |
| 9 | Displays | One bar per display. Option `displays = "main"`. |
| 10 | Audience | Personal first, public later. |
| 11 | Window gap | Set spaceman `[settings.gaps] top` by hand in dotfiles: at least the bar height, suggested height + 4 (see 27). `rebar doctor` warns when windows would cover the bar. rebar never writes spaceman's config. |
| 12 | Workspaces default | Show occupied workspaces + the active one, with app icons. |
| 13 | Wi-Fi | Connected/offline + signal strength only. No SSID, so no Location permission. |
| 14 | Icons | SF Symbols by default. Any module can use a different symbol, or a font glyph (e.g. Nerd Font) instead. |
| 15 | Front app | App name (+ icon) only. Window title is not in v1, so no Accessibility permission is needed. |
| 16 | WM adapters | `WorkspaceProvider` protocol. Spaceman is the only implementation in v1. |
| 17 | Config location | `~/.config/rebar/config.toml`. `REBAR_CONFIG` overrides the path. |
| 18 | Name | **rebar.** Note: `rebar`/`rebar3` is also the Erlang build tool. Fine for personal use. Revisit the CLI name before public release. |
| 19 | Font fallback | `SF Mono` (and any unresolvable font name) falls back to the system monospaced font; `SF Mono` is not installed by name on this machine. `JetBrainsMono Nerd Font` resolves for carbonfox. |
| 20 | Service | `rebar service install` writes a LaunchAgent (`~/Library/LaunchAgents/com.rebar.bar.plist`) instead of SMAppService, since the binary is a bare SwiftPM executable, not an app bundle. |
| 21 | Reading spaceman state | Active workspace per display comes from `ctl debug` (and `workspace-state.json`'s `active` role map on the `< 1 ms` fast path for 1–2 displays, skipping the ~40 ms socket round-trip when `workspace-state.json` changes). Occupied workspaces and their apps come from `workspace-state.json` (`slots` + `floating`), because `ctl debug` `tiles` only lists windows on the active workspace. The support directory is watched for vnode events on a background queue, and only changed `workspace-state.json` bytes wake the main actor (spaceman writes `agent.log`/`journal.jsonl` constantly). |
| 22 | Shared ticker | One adaptive `DispatchSourceTimer`: handlers do due work and return seconds until their next duty; the timer arms for the nearest deadline (default 10 s CPU/RAM sample, 30 s RSSI, 30 s workspace safety poll, minute-aligned clock). This replaced a fixed 1 s tick to stay inside the idle-CPU budget. |
| 23 | Theme presets | Built-in preset style overrides (carbonfox: font, bold, radius 5, `solid`) fold into `[bar]`/`[pill]` only where the user's value still equals the built-in default. |
| 24 | Mouse | `click`/`scroll` keys are parsed and validated, but mouse handling is deferred past the MVP: panels ignore mouse events. |
| 25 | Clean default (2026-12-21) | The first default (transparent bar, a grey box per module, 36 pt, bright accent block) read as stickers. Default is now `style = "solid"`: one 26 pt bar on `bg-base` at 92% with a hairline (`pill_border`), 12 pt regular text, secondary modules (`battery`, `cpu`, `ram`, `wifi`, `now_playing`) in `text_muted`, inactive workspaces in `text_faint`, the active workspace as a `pill_bg_hover` capsule with `accent_text`. Layout membership updated by decisions 33 and 34: CPU/RAM and Wi-Fi are in the default right side; the separator stays off by default. Total top loss: 26 + 8 = 34 pt vs 33 pt for the native menu bar. |
| 26 | Seeing the bar | `rebar snapshot [--dark\|--light]` renders the live bar off-screen to PNG (no Screen Recording grant). Every visual change is checked with it in both appearances. |
| 27 | Height (2026-12-21) | 22 pt bar, 16 pt capsule, text stays 12 pt (20 pt forces 11 pt text, 24+ adds only empty space). spaceman `gaps.top = 26` (bar + 4, half the 8 pt window gap): 26 pt lost at the top vs 33 pt for the stock menu bar + gap. `doctor` warns only when `top` < bar height. |
| 28 | Monochrome default (2026-12-21) | Color only where it carries meaning: app icons show only inside the active workspace capsule (`app_icons = "active"`), the front app is text only, the clock is a muted date + bright time. Text is centered on cap height (optical center) so digits line up with icons. |
| 29 | Native type (2026-12-21) | Match the macOS menu bar (`NSFont.menuBarFont`: system font 13 pt; status area 22 pt): default `font = "system"` (SF Pro with tabular digits), 13 pt text, 14 pt icons, 18 pt capsule. The front app is bold, like the menu bar's app name. New common key `font_weight`. `SF Mono` stays available. |
| 30 | System theme default (2026-12-21) | Default `theme = "system"`: native blur background (`bar.blur`), no hairline (new token `bar_border`), AppKit label opacities for text, monochrome active workspace. `opencode` and `carbonfox` stay one line away. Blur is drawn by the window server, not in rebar's memory. |
| 31 | Anomaly design (2026-12-21) | Applies `docs/research/anomaly-design.md` phases 0–2. Default `theme = "opencode"` as a full preset: 28 pt bar (Anomaly compact row), 22 pt capsule radius 6, padding/gap 16, SF Pro 13 regular everywhere (no bold front app, decision 32), 16 pt icons, blur under a 92% `bg-base` bar with a 1 px hairline. Colours: OpenCode v2 neutrals + `anomaly-rune-ui` steel-blue accent and status inks; faint `#9a9a9a`/`#666666`. Active workspace = `pill_bg_selected` (layer-03) + 1 px `pill_rim` + accent ink (neutral selection, accent never a block). `pill_bg_hover` renamed `pill_bg_selected` (old key still accepted). `system` keeps menu bar geometry (22/18, faint 55%); `carbonfox` is always dark with legible muted text. Workspace spacing per decision 33; icons follow `icon_size`; date and time read as one unit; low battery and offline Wi-Fi colour icon + text with warning ink; paused music steps down to faint; the error badge is a neutral capsule with a danger icon and ink; new pills fade in over 0.15 s; borders are one physical pixel; named fonts honour `medium` and tabular digits. A contrast test holds every built-in text role ≥ 4.5:1. spaceman `gaps.top = 32`. |
| 32 | One weight (2026-12-21) | Live look: the semibold front app and medium text read as bold. Every module uses `bar.font_weight` (regular); hierarchy comes from tone (text / muted / faint), not weight. Set `font_weight` per module to emphasize. |
| 33 | Even spacing (2026-12-21) | Measured from snapshots: module gap 16, inside a module 4 (icon–text, date–time). Workspaces: one 12 pt gap between digits and between the active capsule edge and its neighbours; only the active capsule is padded (6 pt). `cpu` and `ram` are back in the default right side. spaceman `gaps.top = 32`. |
| 34 | Wi-Fi in default layout (2026-12-21) | Wi-Fi is in the default right side between `ram` and `battery` (macOS order: signal/battery/clock at the far right). Out of the box the default layout is `left = ["workspaces", "now_playing"]`, `center = []`, `right = ["front_app", "cpu", "ram", "wifi", "battery", "clock"]`, so `wifi` renders without a config file. |
| 35 | Fullscreen hides the bar (2026-12-21) | A display's bar hides (`alphaValue = 0`, skipping redraws while keeping desktop Space attachment so exit is instant) while a visible on-screen layer-0 window from another process covers that display's bounds (`CGWindowListCopyWindowInfo`, reading only owner PID, layer, alpha and bounds — no `kCGWindowName`, so no Screen Recording or Accessibility grant). Native fullscreen apps and fullscreen browser video both qualify; overlays (menu bar, Dock, wallpaper) and transparent windows (`alpha <= 0`) are ignored. Per display: other displays keep their bar. Checked on app activation, active-space change, app termination and display resync/wake, with short post-animation settle re-checks and a 5 s shared-ticker fallback. |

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
- **Event-driven first.** Timers are only used where macOS offers no notification (CPU, RAM, spaceman fallback). All timers share **one** adaptive `DispatchSourceTimer` ticker with generous leeway, armed for the nearest due duty so the CPU can sleep between ticks. The ticker stops while displays sleep and when no module needs it.
- **Redraw only what changed.** Each module renders into its own `CALayer`. A state change marks only that module dirty. Text lines and app icons are cached, keyed by (string, font, color).
- **Fullscreen hides the bar.** A display whose bounds are covered by another process's visible on-screen layer-0 window (native fullscreen app, fullscreen browser video) hides its panel (`alphaValue = 0`) and skips redraws until restored, keeping desktop Space attachment so returning from fullscreen is instant. Detection reads only window bounds/layer/alpha/owner PID (`CGWindowListCopyWindowInfo`), never window titles, so it needs no Screen Recording or Accessibility grant; non-zero layers, transparent windows and rebar's own panels are ignored. Event-driven triggers are `NSWorkspace.didActivateApplicationNotification`, `NSWorkspace.activeSpaceDidChangeNotification`, app termination and display resync/wake, plus short post-animation settle re-checks and a 5 s shared-ticker fallback. Per display: other displays keep their bar.
- **No new processes, ever.** No `osascript`, `pmset`, `iostat` or `spaceman ctl` per update. Everything uses in-process APIs.
- **Small images.** App icons are rendered once at the needed pixel size (e.g. 32 px for 16 pt @2x). Only that bitmap is kept; the full `NSImage` is dropped. The cache is LRU with a cap of 32 icons.
- **Lean binary.** Use Foundation/AppKit only plus one tiny TOML parser (vendored, or a ~1k-line hand-written one). No other third-party dependencies.

### 4.1 Data sources

| Module | Source | Update trigger |
|---|---|---|
| workspaces | SpacemanProvider (§5) | socket/file signal + app activation + active-space change; 30 s safety poll over the socket |
| front_app | `NSWorkspace.didActivateApplicationNotification` | event |
| now_playing | `DistributedNotificationCenter`: `com.spotify.client.PlaybackStateChanged`, `com.apple.Music.playerInfo` (payload already has artist/title/state) | event |
| clock | ticker aligned to the next minute (or second if the format has seconds) | timer |
| cpu | `host_processor_info` deltas | timer (default 10 s) |
| ram | `host_statistics64` (memory pressure / used %) | timer (default 10 s) |
| battery | `IOPSNotificationCreateRunLoopSource` | event |
| wifi | `NWPathMonitor` (up/down) + `CWWiFiClient` RSSI _verify: RSSI is readable without Location_ | event + RSSI check every 30 s while connected |
| bar visibility | `CGWindowListCopyWindowInfo` on-screen layer-0 bounds (owner PID, layer, bounds only) | app activation, active-space change, app termination, display resync/wake + 5 s shared-ticker fallback |
| all | `NSWorkspace.didWakeNotification`, `NSApplication.didChangeScreenParametersNotification`, appearance change | event → full refresh |

### 4.2 Windows

- One `NSPanel` per display: borderless, non-activating, `canJoinAllSpaces` + `stationary`, never takes focus. Mouse events are ignored unless a mouse feature is enabled. Level is just above normal windows, below the auto-hidden native menu bar.
- A display whose bounds are covered by a fullscreen window (§3 decision 35) orders its panel out and returns it when fullscreen ends; panels on other displays stay visible.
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
- **Reading state:** sends `debug` and `status` over `~/Library/Application Support/Spaceman/control.sock` (wire format from spaceman `src/control.rs`: one newline-terminated request per connection, `ok\n<payload>` or `error\n<message>` reply, then close). `debug` gives the active workspace per display; `workspace-state.json` (`slots`/`floating`) gives occupied workspaces and their apps, since `debug` `tiles` only lists the active workspace. **Fallback** if the protocol proves unstable: run `spaceman ctl debug` only when a change is signaled, never on a timer, and debounce it to 100 ms.
- **Change signals,** cheapest first:
  1. A vnode `DispatchSource` on spaceman's support dir, filtered by `workspace-state.json`'s mtime (the file is replaced atomically by rename, and sibling logs change on unrelated activity).
  2. App activation/launch/terminate from NSWorkspace.
  3. A 30 s safety poll over the socket plus an mtime check on each ticker fire (no new process). It stops while displays sleep.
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

theme = "opencode"        # opencode (Anomaly) | system (macOS menu bar) | carbonfox | <name of a [themes.<name>] table>
appearance = "auto"       # auto | dark | light

[bar]
height   = 28             # Anomaly compact row; spaceman gaps.top: at least this, suggested height + 4
displays = "all"          # all | main
style    = "solid"        # solid (one bar + hairline) | pills (a box per module) | none
padding  = 16             # left/right inset of the whole bar (Anomaly row_px)
gap      = 16             # space between modules (4 pt grid)
notch    = "avoid"        # avoid | ignore
font      = "system"      # system (SF Pro, like the menu bar) | SF Mono | any installed font name
font_size = 13            # macOS menu bar size
font_weight = "regular"   # regular | medium | semibold | bold; one weight for everything
icon_size = 16            # Anomaly METRICS.icon
blur      = true          # system blur behind a solid bar, like the menu bar

# Module boxes (style = "pills") and the active-workspace capsule.
[pill]
height    = 22
radius    = 6               # OpenCode radius.md
padding_x = 0
border    = false

# Order is left-to-right as drawn. A nested array = several modules sharing one pill.
# Also available: "separator", "spacer"; a nested array shares one pill, e.g. ["cpu", "ram"].
[layout]
left   = ["workspaces", "now_playing"]
center = []
right  = ["front_app", "cpu", "ram", "wifi", "battery", "clock"]

[modules.workspaces]
show      = "occupied"    # occupied (+ active) | all
pinned    = []            # always shown even if empty, e.g. ["1","2","3","4","5"]
app_icons = "active"      # active | all | none   (true/false = all/none)
max_icons = 3
label     = "id"          # id | none
click     = "none"        # none | switch
scroll    = false         # scroll wheel → next/prev

[modules.front_app]
icon      = false         # true = app icon before the name
max_chars = 40

[modules.now_playing]
sources   = ["spotify", "music"]
format    = "{artist} – {title}"
max_chars = 35
hide_when_paused = true
icon      = "music.note"

[modules.clock]
format = "%H:%M"          # strftime, drawn in `text`
date   = "%a %d"          # strftime, drawn first in `text_muted`; "" hides it; icon = "calendar" adds an icon

[modules.cpu]
format   = "CPU {value}%"
interval = 10

[modules.ram]
format   = "RAM {value}%"
interval = 10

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
`hidden`, `font_weight`, `icon` (SF Symbol name), `icon_glyph` (literal glyph + `icon_font`, e.g. a Nerd Font), `icon_color`, `color`, `background`, `font`, `font_size`, `padding_x`.

### 6.3 Themes

`[themes.<name>]` defines or overrides a theme. Every key is optional and falls back to the `system` tokens (an override of a built-in name applies on top of that theme). Each color can be one value or a `{ dark = "...", light = "..." }` pair.

```toml
[themes.mine]
bar_bg   = "#00000000"
pill_bg  = { dark = "#242424", light = "#fafafa" }
text     = { dark = "#fafafa", light = "#161616" }
accent   = "#3b5cf6"
```

## 7. Built-in themes

### `opencode` (default)
OpenCode v2 neutrals (`anomalyco/rune` → `themes/opencode/assets/theme.json`) with Anomaly's calmer shared layer (`anomaly-rune-ui`: steel-blue accent, status inks). Geometry comes from the base defaults (§6.1). Rationale and sources: `docs/research/anomaly-design.md`.

| rebar role | source | dark | light |
|---|---|---|---|
| `bar_bg` | v2 bg-base @ 92% (over the system blur) | `#161616eb` | `#ffffffeb` |
| `bar_border` (1 px hairline) | v2 border-base | `#ffffff1a` | `#0000001a` |
| `pill_bg` (pills style, error badge) | v2 layer-01 | `#242424` | `#fafafa` |
| `pill_bg_selected` (active workspace) | v2 layer-03 | `#3a3a3a` | `#eeeeee` |
| `pill_rim` (1 px ring on the active capsule) | Anomaly top-lit rim | `#ffffff29` | `#0000001f` |
| `pill_border` | v2 border-base | `#ffffff1a` | `#0000001a` |
| `text` | v2 text-base | `#fafafa` | `#161616` |
| `text_muted` | v2 text-muted | `#aeaeae` | `#5c5c5c` |
| `text_faint` | v2 text-faint, raised for ≥ 4.5:1 on every bar surface (rune: `#808080`) | `#9a9a9a` | `#666666` |
| `accent` (reserved: a future filled active style) | Anomaly steel blue, fill-safe | `#4671b3` | `#366dbe` |
| `accent_text` (active workspace label) | Anomaly accent ink | `#8cb8ff` | `#2558b8` |
| `on_accent` (reserved) | — | `#ffffff` | `#ffffff` |
| `success` (reserved) / `warning` / `danger` | Anomaly status inks | `#8de8b8` / `#fcbe54` / `#fc9382` | `#1d6746` / `#7c4b02` / `#7f1f29` |

Rules (Anomaly's laws, §2.2 of the research doc): neutral ladder with one sparse accent (ink, never a block); semantic tokens only; 4 pt geometry, radius ladder 2/4/6/8/10, `R_inner = R_outer − inset`; hairlines before shadows; quiet role-based type with tabular digits; status colour on icon + text only when it means something (low battery, offline, config error); one-shot 0.15 s fades only; verify by looking in dark and light; contrast enforced by `ContrastTests`.

### `system`
Looks like it belongs to macOS: the system blur (`NSVisualEffectView`, `.menu`) with no tint or hairline, AppKit label opacities, monochrome selection. Preset geometry: 22 pt bar, 18 pt capsule, padding 12, 14 pt icons.

| rebar role | dark | light |
|---|---|---|
| `bar_bg` / `bar_border` / `pill_rim` | `#00000000` | `#00000000` |
| `pill_bg` | `#ffffff1a` | `#0000000f` |
| `pill_bg_selected` | `#ffffff26` | `#0000001a` |
| `text` (labelColor) | `#ffffff` | `#000000e0` |
| `text_muted` (secondaryLabel) | `#ffffffb3` | `#000000a6` |
| `text_faint` (55%) | `#ffffff8c` | `#0000008c` |
| `accent_text` | `#ffffff` | `#000000e0` |
| `success` / `warning` / `danger` | `#30d158` / `#ff9f0a` / `#ff8a82` | `#248a3d` / `#c93400` / `#c4000f` |

`rebar snapshot` cannot capture the real blur (the window server draws it); it paints a stand-in tint instead.

### `carbonfox` (your SketchyBar look)
Always dark (`forceDark`), like Anomaly's HUDs: `bar_bg #161616ee`, `pill_bg #282828`, `pill_bg_selected #3a3a3a`, `pill_rim #ffffff1f`, `text #f2f4f8`, `text_muted #a6a6a6`, `text_faint #949494`, `accent_text #78a9ff`, `warning #f2cf76`, `danger #f2639f`. `JetBrainsMono Nerd Font` bold 13, 36 pt bar, 24 pt pill, radius 5.

### Fonts and presets
`system` (or `""`/`SF Pro`) is the menu bar font with tabular digits; `SF Mono` (or any unresolved name) is the system monospaced font; installed fonts pick the family face closest to `font_weight` and get tabular digits. A preset's style overrides apply only where `[bar]`/`[pill]` still equal their built-in defaults.

## 8. CLI

The same binary runs the bar and the commands.

```
rebar                     run the bar (what the login item starts)
rebar config path|show|check [path]
rebar reload              force config reload
rebar doctor              checks: spaceman running? socket reachable? gaps.top ≥ bar height?
                          menu bar auto-hide on? config valid? current memory footprint
rebar service install|uninstall|status    login item via LaunchAgent (~/Library/LaunchAgents/com.rebar.bar.plist)
rebar bench [seconds]     sample phys_footprint + CPU% of the running bar, print min/avg/max
rebar snapshot [--dark|--light] [--out DIR]   render the bar to PNG without screen capture
```

## 9. Setup (your machine)

1. System Settings → Control Center → *Automatically hide and show the menu bar* → Always.
2. In `~/dotfiles/spaceman/config.toml`:
   ```toml
   [settings.gaps]
   top = 32   # rebar height 28 + 4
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
| Display covered by a fullscreen window (native app or browser video) | that display's bar orders out; restored when fullscreen ends; other displays unaffected |
| Nothing playing / no battery (desktop Mac) | module hides itself |

## 12. Milestones

Status: milestones 0–4 are implemented (MVP); mouse features, two-display verification and the §5 items remain open.

0. **Verify** (no product code yet): learn the socket wire format from spaceman's source; confirm `workspace-state.json` changes on switch; confirm CWWiFiClient RSSI without Location; measure an empty AppKit panel's footprint to know the starting baseline.
1. **Skeleton:** SwiftPM project, one panel per display, config loading/validation/live reload, `opencode` theme, clock module. Budget check.
2. **Spaceman:** provider, workspaces module with app icons, front_app.
3. **The rest:** now_playing, cpu, ram, battery, wifi, separator/spacer, carbonfox preset.
4. **Daily-drivable:** `doctor`, `service`, `bench`, notch handling, failure states. Replace SketchyBar.
5. **Later:** `subscribe` request filed upstream with spaceman, mouse features polish, `command` module, popups, AeroSpace adapter, signing + Homebrew cask, final name check.

## 13. Open questions

- Is a native auto-hide menu bar over rebar acceptable when it slides down? (It covers rebar while it's shown. That was the same with SketchyBar.)
- Should `now_playing` also support browsers? (No reliable public API since macOS 15.4. Assumed **no**.)
