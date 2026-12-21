# rebar

A tiny native macOS status bar built to sit on top of [spaceman](https://github.com/anomalyco/spaceman).
One process, one TOML file (`~/.config/rebar/config.toml`), ≤ 20 MB with everything on.

See [SPEC.md](SPEC.md) for the full behavior, config schema and design decisions.

## Install

### Homebrew tap (source build)

The formula lives at [`Formula/rebar.rb`](Formula/rebar.rb) and builds from source with
`swift build -c release`. It needs the repository to be public and a release tag; before
tagging `v0.1.0`, copy the formula into the `<user>/homebrew-tap` repository and replace the
placeholder `sha256` with the tag tarball hash (`curl -L <tarball> | shasum -a 256`).

```sh
brew tap <user>/tap
brew install <user>/tap/rebar
rebar service install      # login item: ~/Library/LaunchAgents/com.rebar.bar.plist
```

`rebar service uninstall` removes it; `rebar service status` checks the LaunchAgent.

### From source

```sh
swift build -c release
.build/release/rebar service install
```

`rebar --version` prints the git tag baked in at build time (read from `.git` by a local
SwiftPM build plugin, no process spawn), or `0.1.0` when the checkout has no tag.

## Setup

1. System Settings → Control Center → *Automatically hide and show the menu bar* → Always.
2. In spaceman's `config.toml`, set `[settings.gaps] top` to at least the bar height (height + 4
   is suggested; default bar is 28 pt → `top = 32`).
3. Optional config at `~/.config/rebar/config.toml`; run `rebar doctor` to check the environment.
4. `rebar service install`, then quit SketchyBar if it was running.

## CLI

```
rebar                     run the bar (what the login item starts)
rebar config path|show|check [path]
rebar reload              force config reload
rebar doctor              check config, spaceman, gaps.top, menu bar auto-hide, memory
rebar service install|uninstall|status
rebar bench [--spawns] [seconds]
rebar snapshot [--dark|--light] [--out DIR] [--delay S] [--notch]
rebar --version
```

`rebar bench` reports physical footprint and CPU over the whole window. CPU average is
`(CPU time delta ÷ wall time delta)` from `proc_pid_rusage`; per-second samples are only used
for the max. `--spawns` counts direct child processes over the window (must be 0). The display
names the total CPU and wall seconds so it can be compared with `ps -o cputime= -p PID`.
`rebar snapshot --notch` simulates a centered notch so notch layout and overflow truncation
(`now_playing` first, then `front_app`) are visible without a notched Mac.

## Measured numbers

Machine: **Apple M1 (arm64), 8 GB RAM, macOS 15.8.4 (24H326)**. Target configuration: all
modules enabled, 2 displays. Commands: `rebar bench 60` and `rebar bench --spawns 60` (the
latter counts direct child processes; must be 0).

> **Needs lead rerun after merge.** These numbers were not measured in the milestone 13
> worktree because nine agents share the same macOS session and the bar must not be launched
> here. Run `scripts/check` (or `rebar bench 60` and `rebar bench --spawns 60` against the
> running bar) on the target machine and paste the real values below before release.

| Metric | Budget | Measured | Command |
|---|---|---|---|
| Memory (phys_footprint) | ≤ 20 MB steady | _pending lead rerun_ | `rebar bench 60` |
| Idle CPU (whole-window avg) | ≤ 0.1% | _pending lead rerun_ | `rebar bench 60` |
| Process spawns | 0 | _pending lead rerun_ | `rebar bench --spawns 60` |

### Why the old bench disagreed with `ps` cputime

`proc_pid_rusage`'s `ri_user_time` and `ri_system_time` are Mach absolute-time ticks, not
nanoseconds. On Apple Silicon the timebase is 125/3 (24 MHz), so treating ticks as nanoseconds
under-reports CPU by ~41.7×. `BarProcess` converts with `mach_timebase_info` before taking
deltas, matching `getrusage` and `ps` cputime; the bench then divides the total CPU delta by
the wall-time delta over the whole window instead of averaging rounded per-second rates.

## Credits

Design rules follow Anomaly's design work; rebar is an independent project.

## License

MIT (added at milestone 14).
