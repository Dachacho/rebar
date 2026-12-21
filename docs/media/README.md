# Demo media

The README is meant to show three short GIFs, saved in this folder and referenced by the `<!-- … -->`
placeholders in the top-level `README.md`:

| File | Shows |
| --- | --- |
| `workspace-glide.gif` | Switching workspaces: the active capsule glides and resizes to the new chip, app icons follow, chips stay put. |
| `popup.gif` | Opening a popup (clock or CPU) under a module and closing it with Escape / a click outside. |
| `live-config.gif` | Editing `config.toml` while the bar is running: theme/layout changes apply live; an invalid edit keeps the last valid bar and shows the error badge. |

These GIFs are not checked in yet because they need a live capture of the bar on the release
machine. To record them:

1. Use a clean test config (`REBAR_CONFIG=/tmp/rebar-demo.toml`) so no personal app names, window
   titles or workspace layouts leak into the frames.
2. Record a 5–8 second clip of the bar with the macOS screen recorder (or `screencapture -v`),
   cropped to the top strip of the screen including a little desktop below the bar. Capture at
   Retina scale, then export a GIF at roughly 1000–1200 px wide and ≤ 5 MB.
   QuickTime + Gifski or `ffmpeg` both work; neither is a dependency of rebar.
3. Save the files here with the exact names above, then remove the surrounding `<!--` / `-->` from
   the image lines in `README.md` (or replace them with standard Markdown image tags).
4. For dark and light coverage, capture the main GIFs in dark appearance; a light still or a second
   GIF is welcome in the popup or config clip.
5. Check that the GIF loops cleanly and has no menu bar / notification overlays covering the bar.
