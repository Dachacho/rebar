# rebar

Native macOS status bar for spaceman. `SPEC.md` is the source of truth; read it before any change, and update it in the same change when behavior or decisions move.

## Working agreements

- One milestone (SPEC §12) per task. Finish it, run `scripts/check`, stop.
- Never invent the spaceman socket protocol. Read it from spaceman's source (github.com/anomalyco/spaceman) and cite the file in a comment.
- Do not touch `~/Library/Application Support/Spaceman/` except to read. Never write spaceman's config.
- Ask before adding a dependency. The answer is almost always no.

## Hard limits

- ≤ 20 MB phys_footprint, all modules, 2 displays. ≤ 0.1% idle CPU. Over budget = bug.
- Zero process spawns in steady state. No `Process`, `osascript`, `pmset`, `spaceman ctl` on a timer.
- AppKit + Core Animation + CoreText only. No SwiftUI, no WebKit, no Combine.
- No network access. No telemetry.

## Code shape

- Swift 6, SwiftPM, strict concurrency. Main actor owns AppKit; sources run off-main and publish immutable state.
- Files under 400 lines. One module per file in `Sources/Rebar/Modules/`.
- Event-driven first. Polling only through the shared ticker, never a private `Timer`.
- Redraw only dirty modules. Cache text and icons; never keep full-size `NSImage`s.
- Early returns, `let` over `var`, no force unwraps outside tests, no `print` (use `os.Logger`).

## Config

- `~/.config/rebar/config.toml`, `version = 1`, unknown keys are errors with line:col.
- Invalid edit keeps the last valid config. New keys need a default, a SPEC §6 entry, and a validation test.

## Verify

- `scripts/check`: build release, run tests, `rebar config check` on the SPEC example, `rebar bench 60` within budget.
- UI changes: screenshot dark and light, one and two displays.
