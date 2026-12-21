# rebar — spec v0.1

A tiny native macOS status bar built to sit on top of [spaceman](https://github.com/anomalyco/spaceman).
One process, one TOML file, ≤ 20 MB with everything on.

Status: **v0.1 implemented (milestones 0–14).** The milestone 0 _verify_ items were checked against spaceman 0.3.11 and the rune theme; settled details are recorded in §3 and the sections they affect. Milestone 5 verified the remaining v0.1 unknowns (menu-bar signal, Focus source, screen-sharing signal, spaceman error wire format, bench vs `ps` CPU time); findings are in §13 and decisions 41–44.

---

## 1. Goals

1. **Low memory as a hard rule.** With every module enabled, on 2 displays, RSS/phys_footprint stays **≤ 20 MB**, and idle CPU stays at ~0%. That's roughly what `spaceman-agent` itself uses.
2. **One source of truth.** Everything is customized in `config.toml`, by hand or through the settings window (§14.9), which edits the same file and keeps your comments. No scripts, no plugin folder, no rc file. The config works like spaceman's: `version = 1`, unknown keys are rejected, edits apply live, and a broken edit keeps the last valid config.
3. **Clean by default.** Out of the box it follows Anomaly's design laws: OpenCode neutrals, one sparse accent, 4 pt geometry, quiet system type, calibrated status colour, tested contrast, light and dark. `system` (native macOS) is one line away. Every look decision can be overridden from the file.
4. **Spaceman first.** Workspace state comes straight from spaceman. Other window managers can be added later behind an adapter, but v1 ships spaceman only.

## 2. Non-goals (v0.1)

- Calendar events or meetings. The clock popup is a plain month calendar (decision 37).
- Showing the front app's menus inside rebar (needs Accessibility). The native auto-hide menu bar covers File/Edit (decision 38).
- An opencode/agent status module, a theme or plugin store, a per-app sound mixer, an edit-in-place GUI, web widgets.
- Moving third-party menu bar icons into the bar.
- AeroSpace/yabai adapters. Only the protocol exists.
- Network access of any kind, telemetry, auto-update.

## 3. Decisions log

| # | Topic | Decision |
|---|---|---|
| 1 | Spaceman integration | Talk to `control.sock` directly. No new process per update. Later: ask spaceman upstream for a `subscribe` event stream. |
| 2 | Native menu bar | Set to auto-hide (System Settings). rebar sits at y = 0, and the native menu slides over it on hover, the same as the SketchyBar setup. |
| 3 | Memory budget | ≤ 20 MB, fully configured, 2 displays. Measured, not estimated (§10). |
| 4 | Stack | Swift 6 + AppKit + Core Animation/CoreText. **No SwiftUI** (adds ~10–20 MB). No web views. No embedded scripting language. |
| 5 | Extensibility | Built-in modules only for v1. |
| 6 | Modules v1 | workspaces, front_app, now_playing, clock, cpu, ram, battery, wifi, separator, spacer |
| 7 | Mouse | Off by default. Optional `click = "switch"` and `scroll = true` on workspaces. (Superseded by 40.) |
| 8 | Look | Default theme `opencode` (decision 31, Anomaly design); `system` (native macOS) is the other built-in (carbonfox removed by decision 58). Everything can be overridden. |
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
| 31 | Anomaly design (2026-12-21) | Applies Anomaly's design language. Default `theme = "opencode"` as a full preset: 28 pt bar (Anomaly compact row), 22 pt capsule radius 6, padding/gap 16, SF Pro 13 regular everywhere (no bold front app, decision 32), 16 pt icons, blur under a 92% `bg-base` bar with a 1 px hairline. Colours: OpenCode v2 neutrals + `anomaly-rune-ui` steel-blue accent and status inks; faint `#9a9a9a`/`#666666`. Active workspace = `pill_bg_selected` (layer-03) + 1 px `pill_rim` + accent ink (neutral selection, accent never a block). `pill_bg_hover` renamed `pill_bg_selected` (old key still accepted). `system` keeps menu bar geometry (22/18, faint 55%); `carbonfox` is always dark with legible muted text. Workspace spacing per decision 33; icons follow `icon_size`; date and time read as one unit; low battery and offline Wi-Fi colour icon + text with warning ink; paused music steps down to faint; the error badge is a neutral capsule with a danger icon and ink; new pills fade in over 0.15 s; borders are one physical pixel; named fonts honour `medium` and tabular digits. A contrast test holds every built-in text role ≥ 4.5:1. spaceman `gaps.top = 32`. |
| 32 | One weight (2026-12-21) | Live look: the semibold front app and medium text read as bold. Every module uses `bar.font_weight` (regular); hierarchy comes from tone (text / muted / faint), not weight. Set `font_weight` per module to emphasize. |
| 33 | Even spacing (2026-12-21) | Measured from snapshots: module gap 16, inside a module 4 (icon–text, date–time). Workspaces: one 12 pt gap between digits and between the active capsule edge and its neighbours; only the active capsule is padded (6 pt). `cpu` and `ram` are back in the default right side. spaceman `gaps.top = 32`. |
| 34 | Wi-Fi in default layout (2026-12-21) | Wi-Fi is in the default right side between `ram` and `battery` (macOS order: signal/battery/clock at the far right). Out of the box the default layout is `left = ["workspaces", "now_playing"]`, `center = []`, `right = ["front_app", "cpu", "ram", "wifi", "battery", "clock"]`, so `wifi` renders without a config file. |
| 35 | Fullscreen hides the bar (2026-12-21) | A display's bar hides (`alphaValue = 0`, skipping redraws while keeping desktop Space attachment so exit is instant) while a visible on-screen layer-0 window from another process covers that display's bounds (`CGWindowListCopyWindowInfo`, reading only owner PID, layer, alpha and bounds — no `kCGWindowName`, so no Screen Recording or Accessibility grant). Native fullscreen apps and fullscreen browser video both qualify; overlays (menu bar, Dock, wallpaper) and transparent windows (`alpha <= 0`) are ignored. Per display: other displays keep their bar. Checked on app activation, active-space change, app termination and display resync/wake, with short post-animation settle re-checks and a 5 s shared-ticker fallback. |
| 36 | v0.1 scope (2026-12-21) | v0.1 = §14: interaction, spaceman-native state, popups, Focus module, `rebar set`, rules, privacy mode, settings window, `rebar init`, Homebrew, two displays + notch, honest bench, then a polish pass. Chosen after comparing StableBar, SketchyBar, Barik and simple-bar; what none of them have: real spaceman support, spaceman errors in the bar, published footprint, contrast-tested themes, privacy mode, push-only custom modules. |
| 37 | No calendar events (2026-12-21) | The user doesn't use Calendar. Clock popup = month calendar only; no EventKit, no permission prompt. |
| 38 | Menu reveal (2026-12-21) | Keep macOS's own auto-hide menu bar for File/Edit; rebar only gets out of its way (§14.3). No Accessibility. |
| 39 | Settings window (2026-12-21) | A spaceman-style AppKit settings window edits `config.toml` in place, preserving comments and order. Opened from a settings button in the bar, the right-click menu or `rebar settings`. Exists only while open. Supersedes "the file is the UI". |
| 40 | Mouse on (2026-12-21) | Supersedes 7 and 24: panels accept mouse events (still non-activating). Workspaces default to `click = "switch"`, `scroll = true`. Default right side becomes `["front_app", "cpu", "ram", "focus", "wifi", "battery", "clock", "settings"]` (focus hides itself when there's nothing to show; keyboard removed by decision 54). |
| 41 | Menu bar signal (2026-12-21) | Verified on macOS 15.8.4: a mouse-enabled non-activating panel at level 23 receives clicks/moves without becoming key and does not stop the native auto-hide menu bar revealing at the top edge, so no 1 pt pass-through strip is needed. The shown menu bar is a `Window Server` layer-24 window at the display's top edge in `CGWindowListCopyWindowInfo(.optionOnScreenOnly)`; hidden it is absent (present only in `.optionAll` at `y = -height`, `on = false`). Per-display fade uses that metadata (owner/layer/bounds/alpha only; no `kCGWindowName`, no Screen Recording/Accessibility). Trigger checks with permission-free mouse-move monitoring (global monitor + bar tracking area; global monitor skips rebar's own events) plus short shared-ticker settle checks; no steady polling. |
| 42 | Focus source (2026-12-21) | The only reliable source is `~/Library/DoNotDisturb/DB/Assertions.json` + `ModeConfigurations.json`, which requires Full Disk Access (TCC-protected; EPERM without it). `INFocusStatusCenter` is not permission-free (Focus Status prompt + Communication Notifications entitlement; unauthorized it silently returns `isFocused = false`), and private `DoNotDisturb.framework` XPC fails with a BSServiceConnection error without Control Center's entitlement. `focus` is off by default (opt-in only with Full Disk Access); `doctor` explains the grant and disabled state. |
| 43 | Privacy auto removed (2026-12-21) | No reliable in-process, permission-free public signal exists for another app's screen sharing/recording (AppKit/CoreGraphics/ScreenCaptureKit have no capture-state query; `CGDisplayIsCaptured` is legacy `CGDisplayCapture` only; `CGPreflightScreenCaptureAccess` reports only rebar's own grant; private SkyLight watcher symbols are undocumented and not used). `privacy.auto` is removed; privacy mode ships with the manual toggle only. |
| 44 | Spaceman error source (2026-12-21) | Read `last_error` (string or `null`) from the existing `status` reply JSON (`ok\n{...}\n`, spaceman v0.3.11 `src/app/app_loop/controls.rs:56-70`, field line 67; wire format `src/control.rs:128-156, 215-237`). Failed window operations are not `error\n` replies: they arrive as `last_error` strings `"<n> window operation failed"` / `"<n> window operations failed"` (`src/app.rs:116-133`), set on partial worker failure (`src/app/app_loop/status_text.rs:100-113`) and cleared by the next clean cycle (`:112-114`) or when tiling stops (`src/app/app_loop.rs:615-616`). `last_error` is a general agent error string; the badge uses the existing refresh signals and a 30 s TTL. |
| 45 | Config schema (2026-12-21) | `ConfigSchema.keys` is the single table for every key: path, type, default, range/enum, doc and typed get/set. Defaults in the typed config structs read it; validation, unknown-key rejection, serialization, `rebar init` and future settings forms read it. `rebar init` renders the defaults with schema docs plus commented references for unset common keys and theme tokens. `--force` overwrites an existing `config.toml.bak`. |
| 46 | Keyboard short names (2026-12-21) | Removed by decision 54. |
| 47 | Custom modules + control socket (2026-12-21) | `[modules.custom.<id>]` accepts `format` (default `"{text}"`), `private` (default false) and the common keys (`icon` is the slot's default symbol); ids are 1–64 ASCII letters/digits/`_`/`-`, starting alphanumeric, arbitrary count. Layout names them `"custom.<id>"` and must reference a declared id. The running bar serves `~/Library/Caches/rebar/rebar.sock` with mode `0600`, one newline-terminated request per connection (`get <id>`, `set <id> <json>`), `ok\n<payload>\n` / `error\n<message>\n` then close, off-main I/O; values live in memory only and unknown/undeclared ids return `error`. `rebar get <id>` prints `text=`, `icon=`, `color=`, `hidden=` lines. |
| 48 | Spaceman-native details (2026-12-21) | The floating-window indicator was removed (decision 60). The workspaces error dot reads `status.last_error` (`src/app/app_loop/controls.rs:56-70`; failed window ops since PR #695, `src/app/app_loop/status_text.rs:100-119`), shows the message in a small hover tooltip until spaceman clears it or 30 s, and clears on the shared ticker (no faster polling). `gaps.top` (read-only from spaceman config, `top` else `outer` else 0) below bar height shows the far-right error badge once per (gap, height) for 30 s. |
| 49 | Rules and privacy implementation (2026-12-21) | `[[rules]]` entries evaluate in order per display on the events their keys already have: power (`battery`/`ac` from IOKit power source), display (`builtin`/`external` from `CGDisplayIsBuiltin`), front app bundle id, and `privacy = true|false`; every key in `when` must match. Later matching rules override earlier `hide`/`show` for the same module. Names validate against built-in modules and `custom.<id>`. Hidden modules are removed before layout (`SectionBuilder`), so remaining pills keep layout order, section alignment, and gaps; a fully hidden group pill disappears. Privacy mode is manual only (decision 43). `rebar privacy on|off|toggle` sends `privacy <action>` over the owner-only `0600` Unix socket `~/Library/Caches/rebar/rebar.sock` (`ok\n<on|off>` / `error\n<message>`, same shape as spaceman's socket), and the right-click menu carries a Privacy mode checkbox. Privacy hides `now_playing`, the `front_app` name (icon stays), workspace app icons, and `[modules.custom.<id>]` with `private = true`; a faint `eye.slash` (`text_faint`) at the start of the right section marks the mode. |
| 50 | Interaction implementation (2026-12-21) | A transparent non-activating interaction panel covers each bar minus a top 1 pt pass-through strip (verified fallback, SPEC §14.3) and forwards clicks/scroll/hover; the drawing panel ignores mouse events. Workspace chips carry a marker; the active capsule is a separate layer behind pill layers that glides 0.18 s ease-out (0.2, 0, 0, 1), jumping when the row changes. Hover/pressed highlight layers use `pill_bg`/`pill_bg_selected`. `on_click` resolves to `default | none | open <target>` (NSWorkspace, never a shell), with defaults per §14.1; built-in `settings` module (`slider.horizontal.3`, `text_faint`, hover `text`) posts the open-settings notification. Menu reveal detection uses `Window Server` layer >= 20 full-width top-edge windows via `CGWindowListCopyWindowInfo`; that display's content fades 0.15 s (instant under Reduce Motion). |
| 51 | Popup implementation (2026-12-21) | One `PopupHost` owns a single borderless non-activating `NSPanel` created on open and released on close; anchor and shadow geometry follow §14.5 (`PopupGeometry` centers on the clicked pill, clamps 8 pt inside its screen, 6 pt below the bar). Live data refreshes every 2 s only while open through the shared ticker. Calendar, CPU (load/thermal/top processes via in-process libproc), RAM (host_stats64/swapusage/rusage) and battery (IOPS + AppleSmartBattery) documents are pure `PopupModel` builders; Activity Monitor opens with `NSWorkspace`. Shared ticker duty keeps the open popup fresh; it closes on outside click, Escape, display change, and when its module disappears. |
| 52 | Ship-ready implementation (2026-12-21) | Notch `avoid` clamps left pills to `auxiliaryTopLeftArea.maxX` and right pills to `auxiliaryTopRightArea.minX`; center moves right of the notch. Overflow truncates `now_playing` text first, then `front_app`, keeping icons; `rebar snapshot --notch` simulates a 200 pt centered notch. `rebar bench` reports average CPU as whole-window `(CPU delta / wall delta)` from `proc_pid_rusage` (with total CPU seconds printed for `ps` comparison), per-second samples only for max, and `--spawns` counts child processes via `proc_listchildpids`/`ri_child_*` deltas (budget 0). `rebar --version` is generated from the git tag by a local build plugin without spawning a process; `Formula/rebar.rb` builds from source with `swift build -c release`. |
| 53 | Settings implementation (2026-12-21) | The settings window is a normal titled 720×520 AppKit `NSWindow` with sidebar sections Look/Layout/Modules/Theme colors/Rules & privacy/General, built on open and released on close, opened from the settings module, right-click menu or `rebar settings` over the control socket. Edits go through `FormatPreservingEditor` (value-span replacement, key insertion at table end with schema doc, key deletion, atomic symlink-target-preserving writes, 150 ms debounce); `SettingsConfigModel` validates each edit against the loader, keeps the last valid state, watches hand edits, and disables editing with a line:col banner while the file is invalid. `rebar bench --settings` checks memory ≤ 40 MB while open and recovery to ≤ 20 MB within 10 s. Schema metadata for forms is derived from the single `ConfigSchema.keys` table. Layout and look superseded by decision 57. |
| 54 | No keyboard module (2026-12-21) | The user found the input-source indicator noise. The `keyboard` module, its source, config keys and click default are removed entirely; `[modules.keyboard]` is now an unknown-key error. |
| 55 | Safety fixes before v0.1 (2026-12-21) | (1) The settings window writes compare-and-swap: before writing it checks the file still matches what it last read or wrote, and a hand edit always wins over a pending settings change (never overwritten). (2) The `[privacy]` table and `privacy.auto` are gone from the loader, schema and settings (they promised screen-sharing protection that decision 43 dropped); `[privacy]` is now an unknown-key error. (3) Only one bar per session: an exclusive `flock` on `~/Library/Caches/rebar/bar.lock`, released by the kernel on exit or crash; a second `rebar` prints a message and exits 0 (so a login item never retries); `rebar snapshot` never takes the lock. (4) The Homebrew formula and README point at the user's repository, never Anomaly's organization. |
| 56 | Settings window in its own process (2026-12-21) | The settings window runs in a short-lived `rebar settings` process, not in the bar. Measured: opening it in-process left ~6 MB of AppKit one-time state (CoreUI control images, malloc arenas) in the bar for good (14 → 20 MB), which no amount of releasing could return. The bar launches `rebar settings` once per user action (settings button, menu, `rebar settings`); a second open brings the window forward (exclusive `flock` on `~/Library/Caches/rebar/settings.lock`, pid in `settings.pid`); `rebar settings close` over the socket sends it SIGTERM, which closes the window and flushes a pending edit. The bar picks up edits through the normal config live reload. This is the one process the bar starts, and only on a click, never in steady state. `rebar bench --settings` now fails if the bar keeps more than +0.5 MB after the window closes. |
| 57 | Settings window redesign (2026-12-21) | The first settings window was a schema dump: right-aligned labels, every key a row (icon glyph, icon font, colour strings), raw config values, no grouping. Rebuilt on spaceman's settings grammar (`spaceman:docs/design-system.md`) in AppKit: sidebar + raised panel, cards of fixed-height rows on one text rail and one control rail, OpenCode neutrals, one regular weight, plain-word labels. Pages are General, Bar, Layout, Modules, Colors, Rules; rarely-changed per-module keys stay in config.toml. `rebar settings --snap` renders every page for review. |
| 58 | Two themes and a polish pass (2026-12-22) | Built-ins are `opencode` (default) and `system`; `carbonfox` is removed (`theme = "carbonfox"` is an unknown-theme error unless you declare `[themes.carbonfox]`), with the preset hooks only it used (font, weight, radius, forced dark). `system` moves to 24/20 pt, 15 pt icons and stronger label ink because its icons read as disabled. Bar: the battery is a drawn gauge at the exact level with a bolt and `success` fill while charging (a set `icon` still wins); "CPU 8%" splits into a faint label and a bright value unless `color` is set; hover and click targets extend up to 6 pt into the gap so highlights no longer touch the text; an opaque active capsule casts a 1 pt shadow; `pills` style pads its boxes 8 pt. Popups: header number + meter, hairlines, process bars, filled today; the shadow comes from the window (the old layer shadow was clipped by its own window), the open animation moves the window, and translucent themes get real blur (they were nearly transparent). Settings: themes are picked from live previews. Fixed: per-process CPU was 41.7× too low on Apple Silicon. |
| 59 | The workspace row is a map (2026-12-22) | Supersedes the active-only icons of 28 and the spacing of 33. Every occupied workspace shows its apps (`app_icons = "all"`, `max_icons = 3`, decision 62), at 70% opacity where you are not, so you can see where an app is before switching. Every chip reserves the capsule's 6 pt padding, so switching moves only the highlight (before, workspace 2 moved 72 pt when going from 1 to 3). A workspace visible on another display has a hairline outline. The row is never dropped: overflow gives up music text, then the app name, then icons (the same cap for every workspace), then the ids farthest from the active one behind a faint "…"; with a notch only the crowded side shrinks. An id shows whenever a chip has no icon, so `label = "none"` leaves no blank targets in privacy mode or on empty workspaces. The order follows spaceman's `settings.workspace_order`. `on_click` works on `custom.<id>` and `focus` (it was accepted and ignored). Privacy mode leaves process names out of the CPU and memory popups. |
| 60 | No floating marker (2026-12-22) | The `square.on.square` shown while the focused window floats is gone, with the focus tracking behind it. It appeared and vanished with focus (System Settings always floats), looked like a stray button, and shifted every later workspace, against 59. Floating apps still count as occupying their workspace. |
| 61 | First release is 0.1.0 (2026-12-22) | User's call. The existing `v0.1.0` tag is local, never pushed and behind the code, so it is recreated on the release commit; tarballs have no `.git`, so `BuildVersion.fallback` carries the number and must be bumped with the tag. `service install` writes Homebrew's `opt/rebar` link instead of the versioned `Cellar` path, which `brew upgrade` deletes. The README leads with "rebar for Spaceman", asks for a look (`rebar snapshot`) before any system change, and has a "Going back" section. |
| 62 | Up to three icons, no window list (2026-12-22) | One icon per workspace hid the second app of a tiled pair, so the default is `max_icons = 3`; extra icons are still the first thing overflow drops from the row. A popup listing every window (opened from the active workspace) was built, tried and removed: spaceman tiles windows side by side, so after a switch everything is already visible, and the list only confused. A click on a workspace switches to it, nothing else. Lettered workspaces map to `A`-`Z` (slot 11 used to read as "11"). |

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
| focus | `~/Library/DoNotDisturb/DB/Assertions.json` + `ModeConfigurations.json` (Full Disk Access; off by default, decision 41) | `_NSDoNotDisturbEnabledNotification` / `_NSDoNotDisturbDisabledNotification` + vnode watch on the DB files |
| custom | in-memory values pushed by `rebar set` over `~/Library/Caches/rebar/rebar.sock` | socket request (no polling) |
| bar visibility | `CGWindowListCopyWindowInfo` on-screen layer-0 bounds (owner PID, layer, bounds only) | app activation, active-space change, app termination, display resync/wake + 5 s shared-ticker fallback |
| all | `NSWorkspace.didWakeNotification`, `NSApplication.didChangeScreenParametersNotification`, appearance change | event → full refresh |

### 4.2 Windows

- One `NSPanel` per display: borderless, non-activating, `canJoinAllSpaces` + `stationary`, never takes focus. It accepts mouse events through a transparent interaction panel covering the bar minus the top 1 pt; empty bar areas do nothing, right-click opens the native menu (decision 41). Level is just above normal windows, below the auto-hidden native menu bar.
- A display whose bounds are covered by a fullscreen window (§3 decision 35) orders its panel out and returns it when fullscreen ends; panels on other displays stay visible.
- Notch-aware: with `notch = "avoid"` on displays with a notch, the left and right sections are clamped to their side of the notch and `center` moves to the right of it; overflow truncates `now_playing` text, then `front_app` (option `notch = "avoid" | "ignore"`).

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
- **States:** _not running_ → the module shows one faint dot and the rest of the bar works normally. _Paused_ (`mode` ≠ automatic) → pills render dimmed and a faint `pause.fill` sits at the end of the module. _Spaceman error_ (`status.last_error`) → a `danger` dot after the last chip; hovering it shows the message in a small tooltip, clearing when spaceman clears it or after 30 s. _busy_ → ignored.
- Workspace IDs: `1`–`10` and `A`–`Z`, as strings.
- `per_display_workspaces = false` (your current setting): every bar shows the same set of workspaces, and each highlights the workspace active on its own display.
- Order: `settings.workspace_order` first, then `1`–`10`, `A`–`Z` (spaceman v0.3.11 `docs/configuration.md:393-400`), read from spaceman's config with the gaps.
- Known limit: with `per_display_workspaces = true`, spaceman resolves `1`–`10` on the *focused* display (`docs/controls.md:226`), so clicking a number on the other display's bar switches the focused one. The socket has no display argument for `switch`; needs an upstream change.

## 6. Config

Path: `~/.config/rebar/config.toml` (or `$REBAR_CONFIG`). If the file is missing, defaults are used. Rules copied from spaceman:
- `version = 1` is required. Unknown keys are an error, reported with line and column.
- Live reload on save (FSEvents, 150 ms debounce). If the new file is invalid, the error is logged, a small error badge shows at the bar's far right, and the last valid config stays live.
- `rebar config check [path]` validates and exits non-zero on error.

### 6.1 Full example (every value shown is the default, plus an example rule)

```toml
version = 1

theme = "opencode"        # opencode (Anomaly) | system (macOS menu bar) | <name of a [themes.<name>] table>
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
padding_x = 0               # style = "pills" uses 8 (and bar.gap 8) until you set them
border    = false

# Order is left-to-right as drawn. A nested array = several modules sharing one pill.
# Also available: "separator", "spacer", "focus", and "custom.<id>" for a [modules.custom.<id>] slot.
# A nested array shares one pill, e.g. ["cpu", "ram"].
[layout]
left   = ["workspaces", "now_playing"]
center = []
right  = ["front_app", "cpu", "ram", "focus", "wifi", "battery", "clock", "settings"]

[modules.workspaces]
show      = "occupied"    # occupied (+ active) | all
pinned    = []            # always shown even if empty, e.g. ["1","2","3","4","5"]
app_icons = "all"         # all | active | none   (true/false = all/none)
max_icons = 3             # most app icons per workspace; fewer when space runs out
label     = "id"          # id | none
click     = "switch"      # none | switch
scroll    = true          # scroll wheel → next/prev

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
first_weekday = "locale"  # locale (system) | monday | sunday | tuesday | wednesday | thursday | friday | saturday

[modules.cpu]
format   = "CPU {value}%"
interval = 10

[modules.ram]
format   = "RAM {value}%"
interval = 10

[modules.battery]
format             = "{percent}%"
low_threshold      = 20   # below this → warning color
critical_threshold = 10   # below this → danger color

[modules.wifi]
show = "icon"             # icon | icon+label   (label = "online"/"offline")

[modules.focus]
enabled = false           # off by default: Focus database needs Full Disk Access

[modules.separator]
glyph = "│"

[modules.settings]
# on_click = "default"    # any module: default | none | open <bundle id | file path | URL>
# slider.horizontal.3 at icon_size; text_faint, hover → text; click opens settings

# Custom push slots (SPEC §14.7): define [modules.custom.<id>] and name it "custom.<id>" in [layout].
# [modules.custom.status]
# icon = "circle.fill"
# format = "{text}"       # {text} is replaced by the value pushed with `rebar set`
# private = false         # hidden in privacy mode

# Context rules (SPEC §14.8): evaluated in order; all keys in `when` must match.
# [[rules]]
# when = { power = "battery" }
# hide = ["cpu", "ram"]
```

### 6.2 Common per-module keys

Every module table also accepts these. Omitted keys inherit from the theme:
`hidden`, `font_weight`, `icon` (SF Symbol name), `icon_glyph` (literal glyph + `icon_font`, e.g. a Nerd Font), `icon_color`, `color`, `background`, `font`, `font_size`, `padding_x`, `on_click` (`"default"` | `"none"` | `"open <bundle id | file path | URL>"`).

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
OpenCode v2 neutrals (`anomalyco/rune` → `themes/opencode/assets/theme.json`) with Anomaly's calmer shared layer (`anomaly-rune-ui`: steel-blue accent, status inks). Geometry comes from the base defaults (§6.1).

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
| `accent` (fills only: today in the calendar, popup meters) | Anomaly steel blue, fill-safe | `#4671b3` | `#366dbe` |
| `accent_text` (active workspace label) | Anomaly accent ink | `#8cb8ff` | `#2558b8` |
| `on_accent` (text on `accent`) | — | `#ffffff` | `#ffffff` |
| `success` (charging) / `warning` / `danger` | Anomaly status inks | `#8de8b8` / `#fcbe54` / `#fc9382` | `#1d6746` / `#7c4b02` / `#7f1f29` |

Rules (Anomaly's laws, §2.2 of the research doc): neutral ladder with one sparse accent (ink, never a block); semantic tokens only; 4 pt geometry, radius ladder 2/4/6/8/10, `R_inner = R_outer − inset`; hairlines before shadows; quiet role-based type with tabular digits; status colour on icon + text only when it means something (low battery, offline, config error); one-shot 0.15 s fades only; verify by looking in dark and light; contrast enforced by `ContrastTests`.

### `system`
Looks like it belongs to macOS: the system blur (`NSVisualEffectView`, `.menu`) with no tint or hairline, near-full label ink like Apple's own status items, a lit monochrome selection. Popups sit on the `.popover` material. Preset geometry: 24 pt bar, 20 pt capsule, padding 12, 15 pt icons.

| rebar role | dark | light |
|---|---|---|
| `bar_bg` / `bar_border` | `#00000000` | `#00000000` |
| `pill_bg` | `#ffffff1a` | `#0000000f` |
| `pill_bg_selected` | `#ffffff2e` | `#0000001c` |
| `pill_rim` | `#ffffff1f` | `#00000014` |
| `pill_border` | `#ffffff24` | `#0000001f` |
| `text` | `#ffffff` | `#000000e6` |
| `text_muted` | `#ffffffd9` | `#000000bf` |
| `text_faint` | `#ffffff99` | `#00000099` |
| `accent` / `on_accent` | `#0a6ee8` / `#ffffff` | `#0a6ee8` / `#ffffff` |
| `accent_text` | `#ffffff` | `#000000e6` |
| `success` / `warning` / `danger` | `#30d158` / `#ffb340` / `#ff8a82` | `#1f7a34` / `#a34700` / `#c4000f` |

`rebar snapshot` cannot capture the real blur (the window server draws it); it paints a stand-in tint instead.

### Fonts and presets
`system` (or `""`/`SF Pro`) is the menu bar font with tabular digits; `SF Mono` (or any unresolved name) is the system monospaced font; installed fonts pick the family face closest to `font_weight` and get tabular digits. A preset's style overrides apply only where `[bar]`/`[pill]` still equal their built-in defaults.

## 8. CLI

The same binary runs the bar and the commands.

```
rebar                     run the bar (what the login item starts)
rebar config path|show|check [path]
rebar init [--force]      write a fully commented default config (--force backs up to config.toml.bak)
rebar reload              force config reload
rebar privacy on|off|toggle|status   toggle or read privacy mode in the running bar (over ~/Library/Caches/rebar/rebar.sock)
rebar doctor              checks: spaceman running? socket reachable? gaps.top ≥ bar height?
                          menu bar auto-hide on? config valid? current memory footprint
rebar --version           print the git tag (or release version fallback)
rebar service install|uninstall|status    login item via LaunchAgent (~/Library/LaunchAgents/com.rebar.bar.plist)
rebar bench [seconds]     sample phys_footprint + CPU% of the running bar, print min/avg/max
rebar snapshot [--dark|--light] [--popups] [--out DIR]   render the bar (and every popup) to PNG without screen capture
rebar set <id> [text=…] [icon=…] [color=text|muted|faint|accent|warning|danger|#hex] [hidden=true|false]
                          push values into a running bar's custom.<id> module
rebar get <id>            print the current values of a custom.<id> module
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
| Idle CPU | ≤ 0.1% avg | `rebar bench 60` (whole-window CPU delta ÷ wall delta, from `proc_pid_rusage`, cross-checked with `ps` cputime), Activity Monitor energy column |
| Spaceman switch → bar update | ≤ 50 ms (file/socket signal), ≤ 1 s worst case (poll) | timestamped log in debug builds |
| Process spawns | **0** in steady state | `rebar bench --spawns 60`, `sudo eslogger exec` / `execsnoop` filter on rebar's pid |
| Cold start | < 150 ms to first frame | os_signpost |

A build that goes over a budget is a bug, not a trade-off.

## 11. Failure behaviour

| Situation | Bar does |
|---|---|
| Spaceman not installed / not running | workspaces = one faint dot; reconnects automatically every 5 s |
| Spaceman paused | workspace pills dimmed, faint `pause.fill` at the end of the module |
| Spaceman reports an error (`status.last_error`) | `danger` dot after the last workspace chip; hover shows the message; clears when spaceman clears it or after 30 s |
| Spaceman `gaps.top` < bar height | far-right error badge warns once (30 s notice); `doctor` also warns |
| Socket protocol mismatch (spaceman update) | log once, switch to the `spaceman ctl debug` fallback, `doctor` reports it |
| Invalid config edit | keep last valid config, show error badge, log line:col |
| Display connected/removed | create/destroy that display's bar |
| Display covered by a fullscreen window (native app or browser video) | that display's bar orders out; restored when fullscreen ends; other displays unaffected |
| Nothing playing / no battery (desktop Mac) | module hides itself |
| Focus database unreadable (no Full Disk Access) | `focus` is off by default; with `enabled = true` it stays hidden and `doctor` explains the Full Disk Access grant |
| `rebar set` / `get` while the bar is not running | CLI exits non-zero with "bar is not running"; unknown custom id returns `error` |

## 12. Milestones

Status: milestones 0–14 are implemented for v0.1. One milestone per task; each ends with `scripts/check`, dark + light snapshots and an updated SPEC (§6.1 example + `ConfigTests` copy for every new key, a decisions row for anything decided along the way).

0. **Verify** (no product code yet): learn the socket wire format from spaceman's source; confirm `workspace-state.json` changes on switch; confirm CWWiFiClient RSSI without Location; measure an empty AppKit panel's footprint to know the starting baseline.
1. **Skeleton:** SwiftPM project, one panel per display, config loading/validation/live reload, `opencode` theme, clock module. Budget check.
2. **Spaceman:** provider, workspaces module with app icons, front_app.
3. **The rest:** now_playing, cpu, ram, battery, wifi, separator/spacer, carbonfox preset (removed later, decision 58).
4. **Daily-drivable:** `doctor`, `service`, `bench`, notch handling, failure states. Replace SketchyBar.
5. **Verify v0.1 unknowns** (findings into §13, no product code): §14.3 menu reveal with mouse-enabled panels and a menu-bar-shown signal; §14.6 Focus source; §14.8 screen-sharing signal; §14.2 spaceman error source (read spaceman's `src/control.rs` and the `status` command, cite file:line); §14.13 bench vs `ps` CPU-time mismatch.
6. **Config schema + `rebar init`** (§14.10). No behaviour change.
7. **Interaction:** mouse-enabled panels, workspace click/scroll, capsule glide, hover/pressed, `on_click`, right-click menu, `settings` module, menu reveal (§14.1, §14.3, §14.4).
8. **Spaceman-native:** paused, spaceman errors (§14.2).
9. **Popups:** host + clock, cpu, ram, battery (§14.5).
10. **New modules:** `focus`, `custom` + `rebar set`/`get` (§14.6, §14.7).
11. **Rules and privacy mode** (§14.8).
12. **Settings window** with the format-preserving editor (§14.9).
13. **Ship-ready:** two displays + notch, honest bench, Homebrew tap (§14.11–§14.13).
14. **Polish pass and v0.1.0** (§14.14).

## 13. Open questions

- Is a native auto-hide menu bar over rebar acceptable when it slides down? For v0.1: yes, and rebar fades under it (§14.3).
- Should `now_playing` also support browsers? (No reliable public API since macOS 15.4. Assumed **no**.)

### Milestone 5 findings (2026-12-21, macOS 15.8.4 arm64, two displays, menu bar auto-hide on)

1. **Menu reveal and menu-bar-shown signal (§14.3, decision 41).**
   - **Reveal with mouse-enabled panel:** a borderless non-activating `NSPanel` at `NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) - 1)` (layer 23), `ignoresMouseEvents = false`, covering the top 28 pt of the main display, received `mouseDown`/`mouseUp`/`mouseMoved`/tracking-area events without becoming key (`isKeyWindow == false`). Moving the pointer to `y = 1` still revealed the native auto-hide menu bar over it. On macOS 15.8.4 the top 1 pt pass-through fallback is not needed.
   - **Signal:** `CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID)` shows the shown menu bar as a window with `kCGWindowOwnerName = "Window Server"`, `kCGWindowLayer = 24` (`kCGMainMenuWindowLevel`), `kCGWindowAlpha = 1`, `kCGWindowIsOnscreen = true`, full display width, at the display's top edge (measured main display: `bounds = (0, 0, 1920, 24)`). When hidden it is absent from `.optionOnScreenOnly`; `.optionAll` shows the same window at `bounds = (0, -24, 1920, 24)` with `on = false`. No `kCGWindowName`, Screen Recording, or Accessibility grant was needed.
   - **Per display:** map each on-screen `Window Server` layer-24 window whose bounds touch that display's top edge. Filter owner `"Window Server"` (avoid other apps' layer-24 windows such as `screencaptureui`) and do not hardcode height 24 (notched displays vary). On this Mac only the main display has a menu bar window because Displays have separate Spaces is off; with separate Spaces expect one per display and match by bounds.
   - **Trigger:** no public notification fires for menu bar show/hide. `NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved])` delivered mouse moves; it is documented to need no permission for mouse events (`CGPreflightListenEventAccess`/Accessibility only gates key events). It does not receive events sent to rebar's own panel; the bar's tracking area receives those (both delivery paths verified). Check `CGWindowListCopyWindowInfo` only when the pointer enters/exits the top band, with short shared-ticker settle re-checks (~0.1/0.3/0.6 s) for the reveal/hide animation and no steady polling. Fade that display's bar content alpha to 0 over 0.15 s while shown; restore on hidden.

2. **Focus source (§14.6, decision 42).**
   - **Only working source needs Full Disk Access:** `~/Library/DoNotDisturb/DB/Assertions.json` (active assertions; active mode identifier) and `~/Library/DoNotDisturb/DB/ModeConfigurations.json` (mode names/symbols). The directory is TCC-protected. Measured from a process without FDA: both reads fail with `NSCocoaErrorDomain` 257 ("The file ... couldn't be opened because you don't have permission to view it"); shell `ls` gets `EPERM`. `~/Library/Preferences/com.apple.donotdisturbd.plist` is readable but only contains CloudKit cache, not Focus state. Note: time-scheduled Focus modes may not create an assertion record; an opt-in implementation should also evaluate enabled schedule windows from `ModeConfigurations.json`.
   - **`INFocusStatusCenter` (Intents, macOS 12+) rejected:** not permission-free. It requires `requestAuthorization` (Focus Status permission prompt) and the Communication Notifications entitlement; with `authorizationStatus == 0` (`.notDetermined`) reading `focusStatus.isFocused` silently returned `Optional(false)` (a false negative when focused), and it exposes only a boolean, not the mode. A bare SwiftPM CLI has no entitlements.
   - **Private `DoNotDisturb.framework` rejected:** `DNDStateService`/`DNDState`/`DNDModeConfigurationService` load, but `queryCurrentStateWithError:` returns `BSServiceConnectionErrorDomain` code 3, `"XPC error received on message reply handler"` without Control Center's entitlement. Undocumented and entitlement-gated.
   - **Result/decision 42:** `focus` is off by default; it is opt-in only when the user grants Full Disk Access, and `rebar doctor` explains the grant and why the module is off. No permission-free source exists.

3. **Screen-sharing/recording signal (§14.8, decision 43).**
   - **No reliable public in-process signal:** AppKit/CoreGraphics/ScreenCaptureKit have no "another app is capturing the screen" query. `UIScreen.isCaptured` is iOS only; `CGDisplayIsCaptured` is deprecated (macOS 10.9) and only reports the legacy `CGDisplayCapture` exclusive display capture, not screen recording; `CGPreflightScreenCaptureAccess` reports only rebar's own Screen Recording grant; `kCGWindowSharingState` and `NSWindow.hasActiveWindowSharingSession` are per-window sharing, not global capture; `CGSessionCopyCurrentDictionary` has no capture key (measured keys only session/login fields). Process-presence checks are not a reliable signal (`replayd` is always running). Window-list heuristics cannot identify the capture indicator without private/title data.
   - **Private SkyLight symbols:** `SLSIsScreenWatcherPresent` / `CGSIsScreenWatcherPresent` and `SLSRegisterNotifyProc` exist on macOS 15.8.4 and are callable without TCC (a no-TCC launchd probe returned `false` while idle), and community tools use them to track the system capture indicator. They are private, undocumented, outside the AppKit/Core Animation/CoreText stack, and were not verified against an active capture here; not a shipping dependency.
   - **Result/decision 43:** `privacy.auto` is removed; privacy mode ships with the manual toggle only (right-click menu, `rebar privacy on|off|toggle`).

4. **Spaceman error source and wire format (§14.2, decision 44).**
   - **Source:** spaceman v0.3.11 (tag `505f93b`; identical lines at HEAD `1f956bd`). Control socket `~/Library/Application Support/Spaceman/control.sock`. Client sends one newline-terminated command line (max 4096 bytes, `src/control.rs:26`), half-closes write; server accepts one request per connection, replies `ok\n<payload>\n` or `error\n<message>\n`, then closes (`src/control.rs:128-156` `send`, `:215-237` `handle_client`, `:239-251` `read_command`). Request read timeout 250 ms, response timeout 5 s, client timeout 6 s (`src/control.rs:26-29`); max 4 concurrent clients, excess gets `error\nSpaceman control server is busy; retry shortly` (`src/control.rs:158-160, 196-202`). `status` parses to `Command::Status` at `src/control.rs:272`.
   - **`status` reply:** `src/app/app_loop/controls.rs:56-70` builds compact JSON with `mode` (`automatic`/`paused`/`restoring`/exit label), `busy` (bool), `last_error` (string or `null`, line 67), `active_workspaces` (array). Measured live reply: `ok\n{"active_workspaces":[3,6],"busy":true,"last_error":null,"mode":"automatic"}\n`. Parse the JSON after `ok\n`; key order is not part of the contract.
   - **Errors vs `last_error`:** transport failures (unknown command, invalid arguments, busy, stopping, timeout) use `error\n<message>\n`; failed tiling/window operations arrive in the `ok` JSON as `last_error`. Format: `"1 window operation failed"` / `"<n> window operations failed"` (`src/app.rs:116-123`), recognized by `is_window_operations_failed_error` (`src/app.rs:124-133`). `worker_status_update` stores it when a cycle ends with failed operations (`src/app/app_loop/status_text.rs:100-113`; retained update/shortcut errors win, `:101-109`), keeps it across cancelled cycles (`:85-95`), and clears it on the next clean cycle (`:112-114`) or when tiling stops/pause/quit/restart (`clear_window_operations_failed_error`, `src/app/app_loop.rs:615-616`). `last_error` is a general agent error string (`Update failed:`, `Shortcuts not applied:`, Accessibility required, hotkey/worker messages also use it); window-operation failures are identifiable by the pattern. Rebar already reads `status` in `SpacemanProvider.snapshot()`; no new poll is needed. Badge: show when non-null, clear on null or after 30 s, and treat a changed message as a new error.

5. **Bench vs `ps` CPU time (§14.13).**
   - **Current measurement:** `rebar bench [seconds]` (`BenchCommand.measure`) samples `BarProcess.sample(pid)` from `proc_pid_rusage(RUSAGE_INFO_V4)`: `ri_phys_footprint`, CPU = `ri_user_time + ri_system_time` scaled from Mach ticks with `mach_timebase_info`, wall = `clock_gettime_nsec_np(CLOCK_MONOTONIC)`. Each iteration calls `Thread.sleep(forTimeInterval: 1.0)`, takes one sample, computes `deltaCPU/deltaWall*100`, and feeds `statistics` (min/avg/max). So the printed **avg is the unweighted mean of per-interval ratios**, not the whole-window ratio, and no total CPU time is printed.
   - **No timebase bug remains:** on this macOS 15.8.4 arm64 machine `mach_timebase_info` is 125/3 (24 MHz ticks). A 100% CPU burner sampled for 5.017 s gave raw ticks 117,378,712 → scaled 4.890780 s = 97.49% CPU; `ps -p PID -o cputime=` went from `0:00.29` to `0:05.20` (Δ 4.91 s) — matches within 0.02 s (0.4%). Treating raw ticks as ns would under-report by 41.7x to 2.34%.
   - **Why `ps` looks mismatched:** (a) `ps -o cputime`/`time` is **cumulative since process launch**, including startup/first-frame/render work before the bench window, formatted `M:SS.ss` with 10 ms resolution; compare a **delta** before/after the bench, not the absolute value. (b) Quantization: a live rebar sample had 6.41 ms CPU over 5.025 s (0.128%), while `ps cputime` stayed `0:03.85` before and after (6 ms < 10 ms step); a 60 s window at 0.04% is only 24 ms, so `ps` shows 0.02–0.03 s. (c) Current `BenchCommand` averages per-second percentages unweighted; if `Thread.sleep` intervals vary (load/system nap), its avg differs from `(cpuEnd − cpuStart)/(wallEnd − wallStart)` and from the `ps` delta. (d) `ps` absolute includes earlier history, e.g. a 1h14m old bar at `0:03.81` averages 0.086% lifetime while a clean 60 s bench can read 0.04%.
   - **Recommendations (§14.13):** report `avg = (cpuEnd − cpuStart)/(wallEnd − wallStart)*100` over the whole window from the first/last `proc_pid_rusage` samples; keep per-second samples only for `max`; print total CPU time and wall duration (e.g. `24 ms / 60.0 s`) so it can be compared directly to a `ps -p PID -o cputime=` delta; pin the comparison command and window length in README. Low-CPU bench windows need ≥ 60 s because `ps` is 10 ms quantized.
   - **The one 1.00% run (resolved 2026-12-21):** a `scripts/check` bench on the pre-fix swarm build read 0.602 s CPU over 60 s. Not reproducible since: 5 idle 60 s runs after the keyboard module was removed (decision 54) read 0.028–0.032 s CPU = 0.05%, ~2 wakeups/s. Likely causes, neither confirmed: that build's keyboard source (input-source notifications plus main-thread re-reads), or user activity during the window (every workspace switch or app focus is a redraw). The bench measures a live bar, so a run during active use is not an idle number; run it with hands off.

## 14. v0.1 features

Rules for every item: AppKit + Core Animation only, no new processes (except the on-demand settings process, decision 56), no network, no new dependencies, every new key gets a default + §6.1 entry + validation test, budgets in §10 still hold with every module on and the settings window closed. Motion is only what this section names; all of it is instant when *Reduce motion* is on (`NSWorkspace.accessibilityDisplayShouldReduceMotion`).

### 14.1 Interaction
- Panels accept mouse events but stay non-activating (never take focus, never become key). Empty bar areas do nothing.
- **Workspaces:** click a chip → `switch <id>`; scroll → `next`/`prev` (one step per 40 pt of accumulated delta, natural-scroll aware, max one step per 120 ms). Defaults `click = "switch"`, `scroll = true` (decision 40).
- **Capsule glide:** the active capsule is its own layer, not part of a chip. On an active-workspace change it moves and resizes to the new chip in 0.18 s, ease-out (`CAMediaTimingFunction(controlPoints: 0.2, 0, 0, 1)`). Chips never move. If the workspace row itself changes (chips added/removed), no glide: it jumps.
- **Hover:** a clickable module gets a `pill_bg` capsule (radius `pill.radius`, height `pill.height`) while hovered; pressed = `pill_bg_selected`. No hover on non-clickable modules. Tracking areas only, no polling.
- **`on_click`** (new common key, §6.2): `"default"` (the module's own action: popup or switch), `"none"`, or `"open <target>"` where target is an app bundle id, a file path or a URL (`x-apple.systempreferences:…`). Opened with `NSWorkspace.open`, never a shell. Defaults: wifi → Wi-Fi settings, focus → Focus settings, front_app → none, clock/cpu/ram/battery → popup.
- **Right-click anywhere on the bar:** a native `NSMenu`: Settings…, Privacy mode (checkbox), Reload config, Open config file, Quit rebar.

### 14.2 Spaceman-native
- **App icons:** already shipped (`app_icons`). Keep.
- **Paused:** already dims; add a faint `pause.fill` at the end of the workspaces module while paused.
- **Spaceman errors:** spaceman reports failed window operations in the `status` reply JSON `last_error` field (`ctl status`, anomalyco/spaceman PR #695; exact source and wire format in §13, decision 44). When an error appears: the workspaces module shows a `danger` dot after the last chip; hovering it shows the message in a small popup (§14.5 host); it clears when spaceman clears it, or after 30 s. Never polls faster than the existing signals.
- **Settings sync:** if spaceman's `gaps.top` < `bar.height`, the error badge says so once (`doctor` already checks it).

### 14.3 Menu reveal (decision 38)
- macOS's own auto-hide menu bar provides File/Edit. Verified in milestone 5 (§13, decision 41): moving the pointer to the top edge still reveals it while rebar's panel accepts mouse events; the top 1 pt pass-through fallback is not needed on macOS 15.8.4 (recheck after OS updates).
- While the native menu bar is shown on a display, that display's rebar content fades to 0 over 0.15 s and back when it hides, so the two never stack. Detection: the `Window Server` layer-24 menu bar window's on-screen bounds via `CGWindowListCopyWindowInfo(.optionOnScreenOnly)` (owner/layer/bounds/alpha only, like decision 35), matched per display. Trigger with permission-free mouse-move monitoring plus short shared-ticker settle checks, not steady polling.

### 14.4 Settings button
- New module `settings`: one SF Symbol `slider.horizontal.3` at `icon_size`, `text_faint`, hover → `text`. Click opens the settings window. Default layout: last item on the right, after `clock`.

### 14.5 Popups
- **Host:** one borderless non-activating `NSPanel`, created on open and released on close (no cached popup windows). Anchored under the module, centered on it, clamped 8 pt inside the screen, 6 pt below the bar. Background `pill_bg` (on the `.popover` blur when it is translucent), 1 px `pill_border`, radius 12, padding 14, the window server's shadow. Opens with a 0.15 s fade + 4 pt drop; closes instantly. Closes on: second click on the module, click outside, Escape, display change, the module disappearing. One popup at a time; clicking another module moves it.
- **Content** gives the answer first: a header (title 11 pt `text_faint`, one 24 pt number, its context in `text_muted`, a 6 pt meter), then rows (label `text_muted`, value `text`, tabular digits) in sections split by hairlines. Meter segments are keyed by a dot on their row. Top-process rows carry a small bar relative to the largest. Live data refreshes every 2 s only while open (shared ticker).
- **clock:** month grid, Monday first (`first_weekday` key, default from locale), today filled with `accent` / `on_accent`, weekends `text_faint`; ‹ › to change month; click the title → back to today. No events (decision 37).
- **cpu:** percent in use with a user / system meter, load average 1/5/15, thermal state (`ProcessInfo.thermalState`), top 5 processes by CPU (`proc_listallpids` + `proc_pidinfo` deltas converted from Mach ticks, in-process; 100% = one core, like Activity Monitor). Footer: "Activity Monitor" → opens it.
- **ram:** percent used with an apps-and-system / compressed meter, swap, pressure (`host_statistics64`, `sysctl vm.swapusage`), top 5 by footprint (`proc_pid_rusage` `ri_phys_footprint`). Same footer.
- **battery:** percent, state (charging / on battery / full), time remaining (`IOPSGetTimeRemainingEstimate` / power source dict), power source, cycle count and condition (IORegistry `AppleSmartBattery`), and `low_threshold` + new `critical_threshold` (default 10 → `danger`). The meter is `success` while charging and takes the status ink below the thresholds.

### 14.6 New modules
- **`focus`:** shows `moon.fill` (or the active Focus's symbol if available) in `text_muted` when a Focus is on; hidden when off. Source decided in milestone 5 (§13, decision 42): the only reliable source needs Full Disk Access (`~/Library/DoNotDisturb/DB/`), so the module is off by default, opt-in after granting Full Disk Access, and `doctor` explains. Default layout: before `wifi`.

### 14.7 `custom` modules and `rebar set`
- `[modules.custom.<id>]` declares a slot: `icon`, `format` (default `"{text}"`), `private` (hide in privacy mode), common keys. Layout names it `"custom.<id>"`.
- `rebar set <id> [text=…] [icon=…] [color=text|muted|faint|accent|warning|danger|#hex] [hidden=true|false]` pushes values into a running bar over a Unix socket (`~/Library/Caches/rebar/rebar.sock`, owner-only `0600`, one request per connection, same `ok`/`error` reply shape as spaceman's). The bar never runs anything: scripts push, nothing polls. Values live in memory only.
- `rebar get <id>` prints the current values. Unknown id → `error`.

### 14.8 Rules and privacy mode
- **Rules:** `[[rules]]` entries, evaluated in order, each with `when` and `hide` / `show` (module names). `when` keys (all must match): `power = "battery" | "ac"`, `display = "builtin" | "external"`, `app = "<bundle id>"` (front app), `privacy = true`. Re-evaluated only on the events those keys already have. Example: `[[rules]]` `when = { power = "battery" }` `hide = ["cpu", "ram"]`. Later matching rules override earlier ones; hidden modules are filtered before layout so remaining sections keep order, alignment, and gaps.
- **Privacy mode:** hides `now_playing`, the `front_app` name (icon stays), workspace app icons, and `custom` modules with `private = true`; leaves process names out of the CPU and memory popups; shows a faint `eye.slash` at the start of the right section. Toggled from the right-click menu or `rebar privacy on|off|toggle`. No automatic screen-sharing/recording signal ships: milestone 5 found no reliable in-process, permission-free API (§13, decision 43), so `privacy.auto` is removed and the manual toggle is the only control.

### 14.9 Settings window (decision 39)
- **Window:** a normal titled `NSWindow` (not a panel) laid out like spaceman's settings (decision 57): transparent title bar, a 220-pt sidebar on the deep ground, and a raised content panel inset 8 pt at radius 8. Opens at 860 × 580 (spaceman's smallest), resizable up to any size; cards stop at 720 wide and centre. AppKit only. Opened by the `settings` module, the right-click menu, or `rebar settings`. Runs in its own `rebar settings` process that exits when the window closes (decision 56), so the bar's memory never grows from it.
- **Grammar (from `spaceman:docs/design-system.md`):** one text rail and one control rail; titled cards of 48-pt rows (60 with a description), inset hairline separators, no row hover; section gap 24, label gap 8; type 14 / 13 / 12 / 11 in one regular weight, hierarchy by size and colour; OpenCode v2 neutrals (`SettingsPalette`); sentence case; one line per control, no intro paragraphs, a caption only where a thing needs saying once. Labels are words ("In use", "Plugged in"), never raw config values. Tokens live in `SettingsStyle.swift`; a new size is a new token.
- **Pages:**
  - *General:* theme (a tile per theme with a live preview: OpenCode / System / custom), appearance (Auto / Dark / Light), launch at login (`rebar service`), the config file (Show in Finder, Open), and a Status card of `rebar doctor`'s checks with status dots.
  - *Bar:* style, height, blur, displays, notch; spacing (edge padding, between modules); text (font, size, weight, icon size); pills (height, corner radius, inner padding, border).
  - *Layout:* a card per side (left / center / right); drag modules to reorder or move them between sides, × removes, "Add module…" adds one not in the bar. Module names and icons, not config keys.
  - *Modules:* one card per module with the settings people change, in bar order; modules not in the bar follow, marked. Per-module colours, fonts, icons, glyphs and click actions are config.toml-only (said once in a caption).
  - *Colors:* the current theme's colours in groups (Bar, Text, Pills, Accent, Status), a dark and a light swatch each, writing `[themes.<name>]` overrides; Reset appears only on an overridden colour.
  - *Rules:* privacy mode as a switch (reads and sets the bar's state over the control socket, `privacy status|on|off`), then rules as sentences ("On battery" → "Hides CPU, Memory") with Edit and Remove; Edit opens the rule's card below. Privacy mode stays manual (decision 43).
- **Verify by looking:** `rebar settings --snap DIR [CONFIG]` renders every page, dark and light, without showing a window or writing the config.
- **Writes:** every change edits `config.toml` immediately (150 ms debounce) through the format-preserving editor; the bar reloads through the normal live-reload path, so what you see is the real bar. A hand edit while the window is open updates its controls.
- **Format-preserving editor:** changes only the value span of the edited key; inserts a missing key at the end of its table (creating the table at the end of the file if needed, with the schema's one-line comment); removes a key by deleting its line; never reorders, reformats or drops comments; writes atomically to the symlink's target, keeping its permissions. Tests: an edit changes exactly the intended bytes; round trip of the SPEC example is byte-identical; comments and blank lines survive every operation.
- **Invalid file:** the window shows the error (line:col) in a banner and disables editing until the file is valid again, with an "Open in editor" button.
- **Budget:** the settings process ≤ 40 MB while open (measured 25.5–27.8 MB; the window's open animation is off because it pushed one open in four to 42 MB); the bar itself keeps ≤ +0.5 MB after the window closes (checked by `rebar bench --settings`). The bar starts the settings process with `posix_spawn` (only stdin/out/err inherited, `POSIX_SPAWN_CLOEXEC_DEFAULT`) and ignores SIGCHLD so the kernel reaps it.

### 14.10 Config schema and `rebar init`
- One table in code lists every key: path, type, default, range or enum values, one-line doc. The loader's validation, the serializer, `rebar init` comments and the settings forms all read it, so a new key is added once.
- `rebar init` writes a fully commented default config to `~/.config/rebar/config.toml` (refuses if it exists; `--force` backs up the old one to `config.toml.bak`). Running with no config still works on defaults without writing anything.

### 14.11 Two displays and the notch
- Verify on two displays (the user's setup): each display's bar, per-display active capsule, popups open on the right screen, settings window on the active screen.
- Notch: on displays with `auxiliaryTopLeftArea`/`auxiliaryTopRightArea`, left and right sections are clamped to their side of the notch and `center` moves to the right of it (`notch = "avoid"`). Overflow gives up now_playing text, then front_app text, then workspace icons, then far workspace ids; the active workspace always stays (decision 59). `rebar snapshot --notch` simulates a notch so this is visible without a notched Mac.

### 14.12 Install
- Homebrew tap formula (`brew install <user>/tap/rebar`) building from source with `swift build -c release`; `rebar service install` for login. Needs the repo public: done at milestone 14.
- `rebar --version` prints the git tag.

### 14.13 Honest numbers
- `rebar bench` reports CPU as (CPU time delta ÷ wall time) over the whole window, cross-checked against `proc_pid_rusage`; per-second samples only for the max. The current mismatch with `ps` cputime is explained in §13 (cumulative vs windowed time, `ps` 10 ms rounding, unweighted per-second averaging); print total CPU time over the wall window as well.
- `rebar bench --spawns` counts child processes over the window (must be 0).
- README states the measured numbers with the machine and command used.

### 14.14 Polish pass and v0.1.0
- One pass over every state in dark and light, one and two displays, notch snapshot: spacing on the 4 pt grid (measured, as in decision 33), hover/pressed states, popup alignment, capsule glide timing, error states, privacy mode, empty states.
- README with a GIF (workspace switching with the glide, a popup, live config edit), the numbers from §14.13, install, a config tour, credits to Anomaly's design work (no logos, nothing implying it's official).
- License (MIT), source public without private notes; no tagged release.
