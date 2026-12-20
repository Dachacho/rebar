# The Anomaly look — and how rebar should wear it

**Research brief · 2026-12-21 · no product code changed**

> **Bottom line.** Anomaly's products look good because a small set of relationships is enforced everywhere: a neutral ladder with one sparse accent, semantic tokens, 4-pt geometry and concentric radii, hierarchy from tone and hairlines rather than decoration, quiet role-based typography, calibrated status colour, restrained motion, and "verify by looking" in both appearances. OpenCode supplies the neutral chassis; Anomaly's shared UI layer (`anomaly-rune-ui`) softens OpenCode's accent and status colours into something calmer. rebar already follows many of these laws in its native default. It should keep `system` as the default, fix a set of concrete contrast and optical issues, and turn `opencode` into a real one-line Anomaly preset — not imitate a Rune desktop shell or chase the brand website.

---

## 1. What we studied

This brief synthesises 20 parallel research agents (DeepSeek V4.1 Flash) plus lead verification against primary sources and rebar's own snapshots. Agents covered the Anomaly repository corpus, OpenCode's tokens/desktop/TUI, Rune and `rune-kit`, `anomaly-rune-ui`, Spaceman, Hex, Darkline, brand/web design, typography, motion, colour science, external criticism, rebar's current visuals, implementation feasibility, and three redesign directions. The full agent list is in [Appendix A](#appendix-a--the-research-swarm).

### 1.1 Source map

| Layer | Canonical source | What it gave us |
|---|---|---|
| OpenCode UI tokens (v2) | `opencode:packages/ui/src/styles/tokens/{colors,theme}.css`, `packages/ui/src/styles/theme.css` | The neutral ramp, semantic roles, radii, type, elevation and state tokens. |
| OpenCode desktop | `opencode:packages/desktop/crates/opencode-ui/src/{palette,style}.rs`, `apps/desktop/assets/theme.json`, `docs/assets/app-hero-{dark,light}.png` | Recessed sidebar + raised panel shell, 13-pt UI type, neutral selected states, san-serif chrome. |
| OpenCode website / brand | `opencode:services/site/DESIGN.md`, `https://opencode.ai/brand.md`, `https://opencode.ai` | A stricter web/brand system: square corners, hairlines, OpenMono headings, Inter body, one accent for links/focus/selection. |
| OpenCode TUI / OpenTUI | `opencode:packages/tui/src/theme/assets/v2/opencode.json`, `packages/tui/src/{logo,mini,ui}`, `opentui` | Tonality and hierarchy in pure text; one-cell state glyphs; statusline priority fitting; two-tone key hints. |
| Rune theme + kit | `rune:themes/opencode/assets/theme.json`, `themes/opencode/src/lib.rs`, `crates/rune-kit-core/src/tokens/`, `PLAN.md`, `crates/rune-kit/README.md` | Tokens as data, token schema, component metrics, accent/focus split, springs, headless gallery verification. |
| Anomaly shared UI | `anomaly-rune-ui:README.md`, `src/{theme,color,surface,motion}.rs`, `src/theme/profiles.rs` | The clearest statement of "one Anomaly language": steel-blue accent, calm status inks/washes/rims/signals, contrast + CVD gates, top-lit rims, density profiles, shell grammar. |
| Spaceman | `spaceman:docs/design-system.md`, `agent/src/controls/tokens.rs`, `agent/src/design_tokens.rs`, `agent/src/hud/pill.rs` | 4-pt scale, rails, concentric radius proof table, type roles, token-ratchet test, snapshot proof, native status item, HUD capsule. |
| Hex | `hex:docs/design-system.md`, `src/rune_hud.rs`, `src/rune_hud/*`, `src/rune_ui/*` | Capsule grammar (`R_inner = R_outer − inset`), always-dark HUD, state-by-color-temperature, instant hover, spring-only geometry. |
| Darkline | `darkline:DESIGN.md`, `apps/desktop/src/{chrome,theme_color,theme_color/colors}.rs` | Same kit with a per-app accent ("Verdigris"); light/dark accent pair; focus and selection rules; error pill that is never filled red. |
| rebar | `SPEC.md`, `AGENTS.md`, `Sources/Rebar/**`, `.build/release/rebar snapshot` | Current design, tokens, rendering constraints and measured snapshots. |

`repo:path` means the repository at `github.com/anomalyco/<repo>`, default branch as inspected on 2026-12-21. Full URLs are in [Sources](#sources).

### 1.2 Evidence quality and limits

- **Strong:** design-system docs, token JSON/CSS and rendering code. The numbers and rules in this brief come from those files, not from screenshots.
- **Medium:** our own rebar snapshots. They are real renders of the layer tree but use a synthetic stand-in for the `.menu` blur, and this machine has one built-in Retina display, so two-display parity and real wallpaper contrast were not visually verified.
- **Thin:** external design commentary. Praise is real but mostly adjectival and concentrated on OpenCode/Rune; Spaceman, Hex and Darkline have little independent design criticism. There are no user studies.
- **Not public:** `abattoir` (cited by Darkline/Rune as a motion/UI source), `msg-bot`, and some design review notes. We did not rely on them.
- **Version drift:** `anomaly-rune-ui` pins Rune at `430bfc10`; its copy of `themes/opencode` is byte-identical to `main` at the time of research. OpenCode's `theme.json` is a generated browser dump with no pinned upstream revision; treat "verbatim" tokens as a snapshot, not a permanent contract.

---

## 2. What "Anomaly design" actually is

### 2.1 One chassis, one house layer, many product guides

Anomaly's products do not each have their own design language. The shared base is **OpenCode's v2 token system**: a pure-grey 13-step neutral ramp, semantic roles for background/text/icon/border/overlay/state, 4-pt spacing, radii `2/4/6/8/10`, compact type, and ring-first elevation. Rune packages those tokens as data (`rune-theme-opencode::kit(dark)`). Spaceman, Hex, Darkline, OpenCode Desktop and the shared `anomaly-rune-ui` all consume that kit.

On top, `anomaly-rune-ui` adds Anomaly's own decisions: calmer status inks (words/icons), a higher-chroma signal for tiny dots, washes and rims derived from the signal, a steel-blue accent at lower chroma than OpenCode's indigo, density profiles, and tests that hold contrast and colour-vision separation to explicit floors. Its README introduces the goal: "every Anomaly app draws borders, radii, spacing and type the same way."

Each product then applies its own guide:

- **Spaceman** owns layout tokens (`METRICS`, `WINDOW`, `MODAL`, `KEYS`), rails, row heights, the concentric radius proof table, copy rules, and a token-ratchet test that counts off-scale literals per file.
- **Hex** adds the capsule grammar, always-dark HUD/overlay treatment, and the "hover is instant, and only on one target" rule.
- **Darkline** keeps the kit but swaps blue for a per-app theme colour with separate primary and accent tones; its page, desk and reading-colour choices are product-specific.
- **OpenCode's own sites** follow a stricter web/brand rule set (square corners, hairlines, OpenMono headings, Inter body), which is *not* identical to the app UI's rounded controls.

**Key distinction:** "Anomaly look" is the *shared design behaviour* (how colour, type, geometry, status and motion relate), not a single shell or palette. That is why Darkline can be Verdigris/paper, Spaceman's HUD can be obsidian, Hex's HUD can be always dark, and they still look related.

### 2.2 The ten laws

| # | Law | What it means | Evidence |
|---|---|---|---|
| 1 | **Neutral ladder, accent as punctuation.** | Build hierarchy with tone. Reserve saturation for state, selection or the one action; the primary control can be ink, not blue. | OpenCode grey 50–1200 + single blue (`opencode:packages/ui/src/styles/tokens/colors.css`); "One accent per screen" (`spaceman:docs/design-system.md`, `hex:docs/design-system.md`); OpenCode Desktop's send button and selected rows are neutral (`opencode:packages/desktop/src/shell/...`); Hex's "Edit with agent" is ink. |
| 2 | **Semantic tokens only; one shared kit.** | Views name roles (`text`, `muted`, `faint`, `layer_01`, `border_base`, `danger`, …). Raw colours belong in the theme; components take `Paint`, not literals. | `spaceman:docs/design-system.md` rule 1; `hex:docs/design-system.md` rule 1; `rune:crates/rune-kit-core/src/tokens/kit.rs` ("Components never name raw colours, sizes or fonts outside these fields"); `anomaly-rune-ui` README. |
| 3 | **4-pt geometry, named rails, concentric radii.** | Sizes come from a short scale and named tokens; `R_inner = R_outer − inset`; compact rows sit inside generous outer margins. | `spaceman:docs/design-system.md` ("Allowed steps: 0, 1, 2, 4, 6, 8, 12, 16, 20, 24, 32, 40, 48"); `hex:docs/design-system.md`; `anomaly-rune-ui/src/theme/profiles.rs`; OpenCode radii `2/4/6/8/10`. |
| 4 | **Light from above; lines before shadows.** | Depth comes from opaque surface steps, 0.5-pt top-lit rims / hairline rings and only short drops; cards are nearly flat, floating surfaces carry real shadow. | `anomaly-rune-ui` README ("Light"); `surface.rs`; `rune:themes/opencode/assets/theme.json` shadows (`-0.5px` top highlight + 0.5-pt ring in dark; rings and soft drops in light); `spaceman:docs/design-system.md` deep sidebar + raised panel. |
| 5 | **Quiet role-based typography; mono is spice; numerals are tabular.** | 13-pt chrome with weights around 440/530, few sizes, weight/colour hierarchy instead of extra styles; mono only for code/paths/commands; `tnum` for every changing number; per-size tracking. | `opencode:packages/ui/src/styles/theme.css`; `rune:themes/opencode/src/lib.rs` (UI 13/440/20/−0.04, small 11/440/12/+0.05); `hex:docs/design-system.md` ("reserve `ty.mono` for code, paths, and commands only"); `spaceman:docs/design-system.md` "Typography by role". |
| 6 | **Calibrated status colour.** | Status is a material system, not a bright hex: ink for words/line icons, 8% wash + 20% rim for surfaces, higher-chroma signal for tiny dots. Contrast, luminance ordering and colour-vision separation are tested. | `anomaly-rune-ui/src/color.rs`; README ("Colour"); `theme_tests.rs` WCAG/Stevens/CVD gates; OpenCode's four-part `state-{bg,fg,border,icon}-*`; Hex's status dot rule. |
| 7 | **Restrained motion.** | Hover and direct manipulation land instantly; geometry moves on critically damped springs; exits run faster than entrances; keyboard-invoked overlays like ⌘K have no motion; Reduce Motion becomes a short fade. | `anomaly-rune-ui/src/motion.rs`; README ("Motion"); `hex:docs/design-system.md` rule 5; `spaceman:docs/design-system.md`; `opencode:services/site/DESIGN.md`. |
| 8 | **Native behaviour, unified look.** | The OS owns IME, accessibility, windowing, menus and scroll; the theme owns visual tokens. The look can cross platforms; behaviour follows the host. | `rune:PLAN.md` tenet 5; Spaceman's menu-bar item is native `NSStatusItem`/`NSMenu` (`spaceman:src/status_item.rs`); OpenCode Desktop's rewrite drew accessibility criticism after replacing native widgets (`opencode` issue #72299). |
| 9 | **Plain, declarative copy.** | Sentence case in app chrome (native macOS menus are the title-case exception); one-character "…" for progress and further choices; one line per control; no hype, no rhetorical questions, no colons in headings/buttons. | `spaceman:docs/design-system.md` "Copy"; `hex:docs/design-system.md` "Copy"; `opencode:services/site/DESIGN.md`; `opencode.ai/brand.md`. |
| 10 | **Verify by looking — and enforce.** | Every visual change is rendered headlessly in dark and light and actually inspected. Rules are backed by token lint, compile-time assertions, layout/paint goldens and contrast tests. | `spaceman:docs/design-system.md` rule 7 and "Enforcement"; `hex:docs/design-system.md` rule 6 and "Verification"; `rune:PLAN.md` §6; `anomaly-rune-ui` tests; rebar's SPEC decision 26 (`rebar snapshot`). |

### 2.3 What is *not* the Anomaly look

- **The studio site is not the product UI.** `anoma.ly` is pure black, Helvetica Neue, oversized tight-tracked display type, acid-lime `#e9ff4f` card hovers, a brush-script animated logo and autoplaying audio. Product landing pages (Spaceman, Hex, Darkline, Rune) have their own cinematic or editorial worlds. None of that belongs in a 22-pt utility bar.
- **The web brand guide is not the app guide.** OpenCode's `brand.md` says "use square corners… round only avatars and dots, pills and app icons", and its site uses OpenMono headings. The desktop app uses rounded `4/6/8/10` controls, Inter for chrome and mono only for code. Do not mix the two rule sets.
- **There is no single accent hue.** OpenCode uses blue; Darkline defaults to Verdigris and offers Black-and-white; Hex's site adds periwinkle and warm orange. The invariant is "one accent, used sparingly", not "always `#3b5cf6`".
- **HUDs and overlays are allowed to be exceptions.** Hex's dictation HUD and meeting capsule always draw dark even in light mode. Spaceman's HUD is an opaque obsidian capsule and uses no accent. "Follows the system" applies to the app chrome; a deliberate, documented exception can be part of the system.
- **Rune's custom-drawn shell is not a requirement for the look.** Rune exists because Anomaly wanted one renderer across platforms. rebar has AppKit, Core Animation, CoreText, SF Symbols and the window server's material. Copying the *rules* does not require copying the *renderer*.

---

## 3. Why it works

1. **Scarcity creates salience.** A neutral ladder gives every level a job, so a single blue word, dot, switch or capsule is immediately meaningful. When OpenCode 2.0 made user bubbles always blue, users said the dialogue "visually degrades" from a calm neutral surface; when v2.2 restored neutral surfaces, calm returned. The design is felt most clearly when the accent budget is broken.

2. **One light source makes separate views feel built together.** Every elevated surface is lit from above: a 0.5-pt rim brighter at the top, a faint catch-light in dark mode, short black drops that lengthen with height, frosted glass only for what actually floats. That single rule runs across panels, cards, menus, pickers and HUDs. Combined with a tight radius ladder and fixed rails, unrelated screens look like parts of one object.

3. **Status colour is engineered, not picked.** OpenCode groups every status into `bg / fg / border / icon`; `anomaly-rune-ui` goes further with three materials per role: an *ink* for text/line icons, a *wash* and *rim* derived from the signal for surfaces, and a *signal* with more chroma for dots under 10 pt. Inks are staggered in lightness (dark: ok lightest, danger deepest; light: danger deepest), tested against both WCAG and a Stevens perceptual floor, kept ΔE_OK ≥ 0.045 apart under simulated deuteranopia/protanopia, and constrained so a wash stays a tint (≤ 1.2:1) and a rim stays a hairline (≤ 1.6:1). That is why alert states can be noticeable without looking like alarms.

4. **The typography balances "technical" and "warm".** Inter at 13 pt in off-round weights (440/530) is softer than SF/Helvetica defaults; small tracking shifts (`−0.04` at 13 pt, `+0.04–0.05` at 11 pt) keep letters set tightly without clogging; line height stays compact for controls but generous for prose. Mono is quarantined to code/paths/commands/console, so the UI reads technical without becoming a terminal. Tabular numerals stop live values from jittering. 16/20-grid icons with a thin, consistent stroke and a 10% fill on active items visually match the half-point borders.

5. **"Taste" here is a delivery pipeline.** Rules are not just written; they are checked. Spaceman's `design_tokens` test counts spacing/radius/type literals per file and only lets ceilings go down. `anomaly-rune-ui` uses `const _: () = assert!(..)` for radius chains and density invariants, and tests every neutral/status pair for contrast and CVD separation. Rune's kit gallery locks every story × theme × appearance to a layout and paint hash. Every app can render `--snap` scenes for visual review. Consistency survives because drift is made expensive.

6. **Perceived polish includes speed, quiet and restraint.** External observers consistently say "beautiful", "polished", "behaves well", "feels fast", "clean"; the strongest documented complaints are the opposite: too dark/faint, text too small, accent overused, accessibility lost after a custom-drawn rewrite, and frequent layout churn. Speed and stability are part of the aesthetic. Showmanship (heavy launch sites, flashy demos) attracts praise but also "maximalist" backlash and can make the product feel less trustworthy.

### 3.1 What outsiders see — and where it goes wrong

- **Praise is real but concentrated.** OpenCode (234k+ stars) and Rune (13k+) carry most of the design reputation; Spaceman, Hex and Darkline have much less independent critique. The praise is mostly adjectives: "beautiful", "polished", "best behaved TUI", "the UI is beautiful" (HN threads [49935094](https://news.ycombinator.com/item?id=49935094), [49354348](https://news.ycombinator.com/item?id=49354348), [47597933](https://news.ycombinator.com/item?id=47597933)).
- **Third-party analyses notice the distinctiveness.** shadcn.io's independent catalogue called opencode.ai a site that "reads like a manpage" and avoids a generic shadcn theme ([shadcn.io/design/opencode](https://shadcn.io/design/opencode)). Note that such writeups can lag redesigns: the current site is Inter + OpenMono on neutral greys, not the earlier "Berkeley Mono on cream" description.
- **The recurring risks are legibility and restraint failures.** Dark-mode contrast/small-type complaints (issues [#37428](https://github.com/anomalyco/opencode/issues/37428), [#38062](https://github.com/anomalyco/opencode/issues/38062)), accent overuse ([#52028](https://github.com/anomalyco/opencode/issues/52028)), and accessibility after the Rune rewrite ([#72299](https://github.com/anomalyco/opencode/issues/72299)) are the concrete counterweights to the "sleek" reputation. "Clean" must not become "faint"; "native" must not become "custom-drawn imitation".
- **Interviews point to product philosophy, not visual tricks.** Dax Raad talks about consumer-grade dev tools, progressive disclosure, avoiding the command palette as a "junk drawer", and restraint ([Chats with Kent](https://kentcdodds.com/chats/07/01/product-sense-restraint-and-opencode-with-dax-raad)). The design follows from those priorities.

**Rebar translation:** copy the laws, not the surface area. Keep real AppKit/native accessibility and the system material; keep 13-pt legible type; keep the accent mostly unspent; don't bundle fonts or add continuous animation; protect against drift with tests.

---

## 4. Reference numbers

These are the values worth knowing when changing rebar. Everything here is observed in the cited files unless marked as an inference.

### 4.1 OpenCode v2 core tokens

| Role | Dark | Light |
|---|---|---|
| `bg-deep` (ground behind panels) | `#080808` | `#fafafa` |
| `bg-base` (panel/page) | `#161616` | `#ffffff` |
| `layer-01 / 02 / 03 / 04` | `#242424` / `#2e2e2e` / `#3a3a3a` / `#5c5c5c` | `#fafafa` / `#f2f2f2` / `#eeeeee` / `#dbdbdb` |
| `text-base` / `muted` / `faint` | `#fafafa` / `#aeaeae` / `#808080` | `#161616` / `#5c5c5c` / `#808080` |
| `text-accent` / `icon-accent` | `#a2bcff` | `#3b5cf6` |
| `bg-accent` | `#3b5cf6` | `#3b5cf6` |
| `border-muted / base / strong` | white 8% / 10% / 20% (`#ffffff14/1a/33`) | black 8% / 10% / 20% (`#00000014/1a/33`) |
| `overlay-hover / pressed` | `#ffffff0f` / `#ffffff1a` | `#0000000a` / `#00000014` |
| `border-focus` | `#a2bcff` | `#7698fd` (2.73:1 on white; fails 3:1) |
| `state-fg-success / warning / danger / info` | `#6bd586` / `#f2cf76` / `#f17471` / `#7698fd` | `#198b43` / `#cb9f34` / `#b82d35` / `#3250df` |
| `state-bg-*` | 1200-step dark tints (`#14361d`, `#4b4025`, `#461516`, `#021945`) | 100-step tints (`#e7f9ea`, `#fefaec`, `#fceceb`, `#ecf1fe`) |

Notes:

- The ramp is **pure grey in v2** (R = G = B). Older v1 tokens are slightly warm; Rune's kit still reads a few v1 legacy surfaces, but rebar's `opencode` preset correctly uses only v2 values.
- **Dark mode carries more of its depth in rings and rims than in fills.** `layer-01` vs `bg-base` is only 1.17:1 dark / 1.04:1 light. Dark elevation adds a `-0.5px` top highlight, a 0.5-pt white ring (`#ffffff29`, composited to about 1.6–1.95:1) and short black drops. Light uses a 0.5-pt black ring plus softer drops. If a selected capsule is to read in light mode, its label/ink or rim must carry it; fill alone will not.
- **Rune's raw light `warning` (`#cb9f34`) is 2.46:1 on white; `success` (`#198b43`) is 4.36:1.** Anomaly's shared layer replaces these for text. rebar copying v2 state foregrounds verbatim for 13-pt text is copying a known weakness.
- **Accent text on accent fill does not work:** `#a2bcff` on `#3b5cf6` is 2.76:1 dark; `#3b5cf6` on `#3b5cf6` is 1.00 light. Use `on_accent` white/near-white on fills.

### 4.2 Anomaly's own colour layer (`anomaly-rune-ui`)

| Token | Dark | Light |
|---|---|---|
| Accent fill (steel blue; `oklch(0.60 0.12 258)` / `oklch(0.54 0.14 258)`) | `#5181c7` | `#366dbe` |
| Accent focus ring | `#8fb9f7` | `#3673cb` |
| Accent ink (= info ink) | `#8cb8ff` | `#2558b8` |
| Success ink / signal | `#8de8b8` / `#46c97f` | `#1d6746` / `#04a341` |
| Warning ink / signal | `#fcbe54` / `#f0b429` | `#7c4b02` / `#c27c08` |
| Danger ink / signal | `#fc9382` / `#eb5a46` | `#7f1f29` / `#d0121c` |
| Info ink / signal | `#8cb8ff` / `#5b8def` | `#2558b8` / `#086feb` |
| Status materials | ink for text/line icons; wash = signal @ 8% over surface; rim = signal @ 20%; signal for dots < 10 pt | same rule |

Caveats worth knowing:

- `#5181c7` with `#fafafa` text is **3.79:1**, below AA for 13-pt text. A text-bearing filled capsule needs a slightly deeper steel blue (`#4671b3` dark with white ≈ 4.71:1; `#366dbe` light with white ≈ 5.14:1), or use the neutral capsule + steel-blue ink.
- Focus is a separate blue from the accent: `anomaly-rune-ui` uses `#8fb9f7` dark / `#3673cb` light. OpenCode's default `#7698fd` light is only 2.73:1 on white and fails the 3:1 non-text floor; Darkline replaces focus with its theme accent for that reason. Any future focus ring in rebar must pass 3:1 on both appearances.
- **Opacity / contrast realism:** a 92%-opaque bar over a desktop is not the same as opaque `bg-base`. rebar's current `text_faint` nudges (`#8a8a8a` dark, `#707070` light) only pass 4.5:1 on the base; they drop to 3.93/4.42 on layer-02 and 4.27/4.15 on a worst-case 92% bar. If faint text must stay 13-pt legible everywhere, use about `#9a9a9a` dark / `#666666` light in the `opencode` preset.
- `anomaly-rune-ui` tests edges: status ink on its own wash ≥ 4.5:1; wash ΔE_OK in `[0.02, 0.07]` from surface and ≤ 1.2:1; rim ΔE_OK ≤ 0.16 and ≤ 1.6:1; signal chroma > ink chroma; accent chroma ≤ 0.15 and hue within 12° of info; dots ≥ 3:1 on surface.

### 4.3 Geometry, type, elevation and motion

| Area | Values |
|---|---|
| Spacing | 4-pt base; Spaceman allowed steps `0, 1, 2, 4, 6, 8, 12, 16, 20, 24, 32, 40, 48`; Hex also uses 10 and 14 only as derived concentric values. |
| Radii | `xs 2 / sm 4 / md 6 / lg 8 / xl 10` (OpenCode, Rune). Modal 10–12; dots/switches/HUD capsules = `h/2`. Concentric rule `R_inner = R_outer − inset`. |
| Type (Rune OpenCode theme) | `ui` 13/440/20 tracking −0.04; `ui_medium` 13/530/20 −0.04; `ui_compact` 13/440/16; `small` 11/440/12 +0.05; `small_medium` 11/530/12 +0.05; `body` 14/400/21; `mono` 12/400/18. Weights 440/530/670. |
| Type roles (Spaceman/Hex) | 13–14 titles/rows, 12 descriptions, 11 meta/tags; "step size or colour, never two styles of the same size"; every changing number gets `'tnum' 1`. |
| Icons | 16-pt line glyphs on 16/20-unit grids; 16-pt in rows (28-pt lead column), 14/16/20 in buttons; active nav icons add ~10% fill rather than changing hue. |
| Utility density | gutter 32, row 48, described row 60, compact row 28, sidebar 220, icon 16, dot 8, header 48, panel inset 8, panel radius 10, section gap 24. |
| Shell | 8-pt inset; `bg_deep` ground; `bg_base` raised panel at radius 10; 0.5-pt top-lit ring; two short drops; 48-pt header on the traffic-light centre line. |
| Elevation (dark raised) | top highlight `#ffffff0f 0 −0.5px`, ring `#ffffff29 0 0 0 0.5px`, drops `#0000004d 1px 2px` and `2px 4px`; floating and overlay lengthen the drops. |
| Motion (`anomaly-rune-ui`) | SWIFT 0.22 in / 0.15 out; SNAP 0.22 / 0.16; SETTLE 0.30 / 0.24; DISCLOSURE 0.20 / 0.15; REDUCED 0.15 opacity fade; press scale 0.97 on 0.14 down / 0.22 up; MENU instant-in / 0.18-out; ⌘K no motion. Critically damped. |
| Motion (Rune kit) | control 0.20 s, overlay 0.24 s, disclosure 0.30 s, bounce 0; hover instant enter / 0.1 s ease-out exit; press instant down. |

---

## 5. rebar today

Snapshots below are from `.build/release/rebar snapshot` at commit `a762f91`, defaults, one built-in Retina display. `system`'s blur is a synthetic tint in snapshots; the real window uses `NSVisualEffectView(.menu)`.

| Preset | Dark | Light |
|---|---|---|
| `system` (default) | ![system dark](assets/rebar-system-dark.png) | ![system light](assets/rebar-system-light.png) |
| `opencode` | ![opencode dark](assets/rebar-opencode-dark.png) | ![opencode light](assets/rebar-opencode-light.png) |
| `carbonfox` | ![carbonfox dark](assets/rebar-carbonfox-dark.png) | ![carbonfox light](assets/rebar-carbonfox-light.png) |

### 5.1 What already matches Anomaly's laws

- **The default is genuinely restrained.** `theme = "system"` uses the system blur, no bar hairline, clear `bar_bg`, AppKit label opacities, SF Pro 13, and a monochrome active workspace. App icons are the only saturated objects, and only in the active capsule. That is closer to Anomaly's calm than any "fake dark panel" would be.
- **One accent, used as ink, not paint.** The active workspace is `pill_bg_hover` fill + `accent_text` label (`WorkspacesModule.swift:101-117`), not an accent block. That matches OpenCode Desktop's neutral selection and avoids the "blue bubble" failure mode.
- **Token grammar exists and is mostly semantic.** 14 theme roles live in `ThemeTokens`; dark/light pairs resolve per appearance; `opencode` preserves the v2 neutrals exactly, with a documented `text_faint` contrast nudge.
- **Type craft is present.** Text is centred on cap height (`TextRenderer.swift:89-90`) and the system font uses `monospacedDigitSystemFont` (`:156`). Weight hierarchy (bold front app, bright clock time, muted date/battery, faint inactive workspaces) works at one size.
- **No shadows, no gradients, no glows, no bundled fonts, no continuous animation.** That is the right material budget for a 22-pt bar.
- **Verification exists.** `rebar snapshot --dark|--light` renders the live layer tree; SPEC decision 26 makes it the visual gate. The spec's design decisions (25–30) are explicit and dated.

### 5.2 Gaps ranked by visual impact

| # | Gap | Evidence | Suggested fix |
|---|---|---|---|
| 1 | **`carbonfox` muted text is unreadable, and the preset ignores light mode.** | `textMuted #484848` on `#161616` ≈ 1.96:1 (`Themes.swift:101`); all tokens are single-valued (`Themes.swift:94-109`), so the light snapshot is still a dark slab; `pillBg == pillBgHover`, so a `pills`-style active capsule is not distinguishable. | Either (a) treat it as an explicit dark-only "terminal/HUD flavour" like Hex's HUD and document it, or (b) add light tokens, raise muted to ≥ 4.5:1 (e.g. `#a6a6a6`), and give the active state a distinct token. Fix muted regardless. |
| 2 | **`opencode` light mode has two contrast failures and a nearly invisible active capsule.** | Light `warning #cb9f34` = 2.46:1 on white; light `success #198b43` = 4.36:1; active capsule `#f2f2f2` on a ~`#fdfdfd` bar = 1.10:1 (`Themes.swift:75-91`; measured in agent-16 snapshot). `pill.border = false` by default, so no rim saves it. | Use Anomaly status inks; add a selected-capsule token at `layer-03` (`#eeeeee` light, `#3a3a3a` dark) plus a 0.5-pt top-lit rim, or keep layer-02 + accent ink and accept fill as decorative. |
| 3 | **Clock date and time read as two modules.** | `ClockModule` emits `[date, space(4), time]` (`ClockModule.swift:18-22`); `BarLayout` adds a 4-pt gap on each side, giving 12-pt advance / ~15-pt ink gap, wider than the 14-pt module gap. | Remove the extra spacer or make the date→time gap 4–6 pt visually. The muted date + bright time should read as one unit. |
| 4 | **Workspace rhythm is looser than module rhythm, and the left edge drifts.** | Every chip has `paddingX = 6` plus `.space(2)` between chips (`WorkspacesModule.swift:29-34, 118-124`), giving ~23.5-pt digit gaps; first ink sits ~19.5 pt from the left vs 12.5 pt on the right; if workspace 1 becomes active, first ink moves to 12 pt. Workspace app icons are hard-coded 14 pt (`:113`), ignoring `bar.icon_size`; `carbonfox` sets 13. | Let inactive labels be plain text (no chip padding); pad only the active capsule; start the row so first ink is at the bar padding regardless of which workspace is active; use `bar.iconSize` for app icons. Aim for 12–16-pt inactive gaps on the 4-pt grid. |
| 5 | **The error badge is plain red text and shoves the clock ~108 pt left.** | `errorBadgeModel` is danger text only (`BarLayout.swift:43-51`); reserving its width moves the right cluster (`:137-146`). Snapshot `err/` measured clock start moving from x 1392 → 1283.5 pt. | Make it a compact **capsule with an icon + text** on a neutral surface, danger only on icon/ink (Darkline's rule: "never filled red"). Prefer a placement that doesn't move the clock (centre empty slot, or a fixed icon-only badge at far right) or at least fade it in. |
| 6 | **State styling is inconsistent.** | Low battery tints only `%`, not the battery symbol (`BatteryModule.swift:15-21`; `ModuleSupport.icon` uses `iconColor`). `now_playing` is muted even while playing, so paused looks the same (`NowPlayingModule.swift:17, 27`). Wi-Fi offline only swaps the glyph; label stays muted. Module `font_weight` does not reach SF Symbol weight (symbols use `bar.fontWeight`). | Apply state colour to icon + text together; make paused visibly quieter than playing when `hide_when_paused = false`; pass the module's resolved weight to symbol rendering. |
| 7 | **Dead tokens and stale SPEC text.** | `accent`, `on_accent`, `success` are assigned but never read by the built-in renderer. SPEC §7 labels `accent` as "(active workspace bg)" while the code paints `pill_bg_hover` + `accent_text`. `pill_bg_hover` is not a hover token (mouse is off). SPEC Goal 3 still says "out of the box … monospace text"; decisions 29–30 made the default system SF Pro. | Rename the active token (`pill_bg_selected` / `pill_bg_active`); either wire `accent`/`on_accent` to an optional filled state or remove them; update SPEC §3, §6.1, §7 and the Goal 3 sentence. |
| 8 | **`opencode` is a recolour, not a preset.** | Theme resolution applies style overrides only for `carbonfox` (`Themes.swift:152-181`). `opencode` keeps 22-pt bar, 18-pt radius-5 pill, system font, blur and default gap. | Give `opencode` its own `ThemeStyleOverrides` (see Direction B) so one line of config gets a coherent Anomaly-flavoured bar. |
| 9 | **Hairlines and rims are not at Anomaly precision.** | Root bar hairline uses `1/scale` (`BarRenderer.swift:189-190`), but pill borders use `borderWidth = 1` (`:325`), i.e. 2 physical px on Retina. There is no top highlight or rim on the active capsule. | Use `1/scale` for pill/capsule borders; draw a 0.5-pt top-lit rim in the opencode active capsule (white top ~11–14% in dark, black in light); leave `system` blur alone. |
| 10 | **Everything snaps; that is mostly right, but the error badge makes it obvious.** | Every layer mutation is inside `CATransaction.setDisableActions(true)` (`BarRenderer.swift:193-194, 254-255`). Workspace switches are instant; the error badge popping in and pushing the clock is the jarring moment. | Keep data readouts static. Add a one-shot ~0.15 s fade for appearing/disappearing pills/error badge; only consider a 0.18–0.20 s capsule slide if `rebar bench 60` stays in budget and Reduce Motion is respected. |
| 11 | **Named-font weight/tnum and icon sizing are incomplete.** | `weightedNamedFont` returns nil for `.regular/.medium` (`TextRenderer.swift:160-171`), so `font_weight = "medium"` silently renders regular for installed fonts. Named fonts never get `tnum`. Symbols use bar weight, not module weight. | Fix medium face selection/tnum or document the limitation; treat `icon_size = 14` vs 15–16 as an A/B snapshot decision, not a guess. |

### 5.3 SPEC drift to fix while touching this

- `SPEC.md` §1 Goal 3 says "Out of the box it looks like OpenCode/spaceman: monospace text". After decisions 29–30 the default is native SF Pro 13 + system blur. Rewrite the goal as "clean native macOS by default, with a first-class `opencode` preset one line away."
- `SPEC.md` §7 `opencode` table: `accent` described as active workspace background; `on_accent` described as text on accent. Code uses `pill_bg_hover` + `accent_text` for active. Update the table or implement the label honestly.
- `SPEC.md` §7 says "radii 4/6/8 with R_inner = R_outer − inset", but the default `pill.radius` is 5 and spacing steps include off-scale 14. Either bring defaults onto the ladder or document named exceptions.
- `SPEC.md` §1 Goal 3 also says every look follows light/dark, yet `carbonfox` is single-valued. Make that exception explicit or fix it.
- `SPEC.md` §6.1 default `gap = 14` and `pill.radius = 5` are the two numbers most visibly off Anomaly's 4-pt/radius scales.

---

## 6. How to apply it to rebar

### 6.1 Position

**Keep `system` as the default. Absorb the laws into it ("Native+"). Make `opencode` the coherent Anomaly-branded preset. Treat a capsule rail as an experiment, not a priority.**

Why not switch the default to `opencode` or copy a Rune shell?

1. **A 22-pt strip has no shell.** Sidebar, raised panel, header, traffic-light line, modals and density profiles are window-scale ideas. What survives at 22 pt is law-level: neutral ladder, sparse accent, tonal hierarchy, 4-pt rhythm, concentric corners, quiet type, calibrated status, verify-by-looking.
2. **Native is a feature, not a compromise.** Rune's own tenet is "native behaviour, unified look." rebar gets real AppKit accessibility, system blur drawn by the window server, SF Symbols, tabular system digits and menu-bar typography for free. The Rune rewrite's screen-reader regression is a warning against hand-drawing what the OS already does well.
3. **The evidence points to restraint, not a blue block.** OpenCode Desktop's active tabs/rows are neutral; accent lives in small signals, focus, links and occasional states. `anomaly-rune-ui` calms OpenCode's accent and status colours because the raw ones "shout" or "read as alarms". Quiet is the house style.
4. **The `system` default already passes most laws.** The work is mostly precision, not a new concept.

### 6.2 Direction A — Native+ (recommended default)

*The macOS menu bar that has read Anomaly's rulebook: native material and SF type, on-scale rhythm, proven contrast, accent unspent.*

| Element | Spec | Change? |
|---|---|---|
| Bar | 22 pt, `solid`, `blur = true` (`.menu`), clear background, no hairline | keep |
| Spacing | `padding 12`; `gap 16` (on the 4-pt scale; 12 is the other legal option) | change from 14; verify by snapshot |
| Type | `system` 13 regular; front app bold; clock time `text`; date/battery/other secondary modules `text_muted` | keep |
| Icons | 14-pt SF Symbols, monochrome, inheriting text colour; app icons only in the active capsule; workspace app icons follow `icon_size` | fix hard-coded 14 |
| Active workspace | 18-pt pill, **radius 6** (OpenCode `radius.md`; if you call it a capsule, use 9 = `h/2`); fill `pill_bg_hover` (`#ffffff26` dark / `#0000001a` light); label `accent_text` (white/near-black); inactive `text_faint` at 55% (`#ffffff8c` dark / `#0000008c` light); active-elsewhere `text_muted` | radius 5 → 6; raise faint; verify |
| Tint/spacing | Inactive workspaces have no chip padding; active capsule has ~6-pt side padding; first digit sits at bar padding regardless of which workspace is active; date→time gap 4–6 pt | layout refinement |
| Status colour | Warning ink only for low battery (icon + text); error badge is a neutral capsule with a danger icon + ink (not raw red text); no success/danger decoration; accent stays unspent | error badge + icon tint |
| Motion | Snap by default; one-shot 0.15 s fade for appearing/disappearing state if desired; respect Reduce Motion | optional |

**Code footprint:** small, theme-agnostic, mostly token/layout changes (`Themes.swift`, `WorkspacesModule.swift`, `ClockModule.swift`, `BarLayout.swift`). No new rendering layer.

### 6.3 Direction B — OpenCode Bar (recommended branded preset, `theme = "opencode"`)

*One line of config: OpenCode's neutral chassis, Anomaly's calmer colour and density, in 22–28 pt.*

The key move: `theme = "opencode"` should stop being a recolour and become a **style override** like `carbonfox`. Anomaly's own formula is "OpenCode neutrals + Anomaly accent/status calm", not raw OpenCode state colours.

| Element | Recommended spec |
|---|---|
| Bar | **28 pt** (= Utility `row_h_compact`), `solid`, `blur = true`, `bar_bg = #161616eb` / `#ffffffeb`, bottom hairline `1/scale` in `border-base` (`#ffffff1a` / `#0000001a`). Top loss = 28 + 4 = 32 pt, still 1 pt under the stock menu bar + gap. A compact 22/18 variant can exist later. |
| Spacing | `padding 16` (= Utility `row_px`), `gap 16`; `pill.height 22`, `pill.radius 6` (OpenCode `radius.md`; alternative: 11 = true capsule at 22 pt), `pill.padding_x 0`; app icons only in the active capsule; workspace icons follow `icon_size`. |
| Type | `system` 13, `font_weight = "medium"` (Anomaly's 13/440–530 is closest to SF medium, not bold); front app `semibold`; clock time `text`, date `text_muted`; icons 16 pt (= `METRICS.icon`). Do not bundle Inter/OpenMono. |
| Surfaces | `pill_bg = layer-01`, `pill_bg_selected = layer-03` (`#3a3a3a` dark / `#eeeeee` light), active capsule gets a 0.5-pt top-lit rim (`#ffffff29` dark / `#0000001f` light) — dark elevation's "lit top edge" reduced to one line. `pill_border = border-base` for `pills` style, drawn at `1/scale`. |
| Active workspace | **Quiet default:** `pill_bg_selected` + accent ink `#8cb8ff` dark / `#2558b8` light. **Optional filled variant:** steel-blue fill `#4671b3` dark / `#366dbe` light + white/near-white label (`on_accent`), one filled accent mark. Expose as `[pill] active = "quiet" \| "filled"` (new key) or start quiet-only. |
| Text neutrals | `text #fafafa/#161616`, `muted #aeaeae/#5c5c5c`, `faint #9a9a9a/#666666` (passes 4.5:1 on layer-02 and on a worst-case 92% bar). |
| Status inks | Anomaly inks: success `#8de8b8/#1d6746`, warning `#fcbe54/#7c4b02`, danger `#fc9382/#7f1f29`. Use on icon+text, never as filled blocks. |
| Accent tokens | `accent` = `#4671b3` dark / `#366dbe` light (fill-safe steel blue), `on_accent` = white/near-white, `accent_text` = `#8cb8ff` / `#2558b8`, `pill_bg_selected` = layer-03. Retire `pill_bg_hover` as the active token. |
| Motion | Same as Native+: snap; optional one-shot fades; no continuous motion. |

**Today's preview:** you can approximate much of B with existing keys by setting `bar.height = 28`, `padding = 16`, `gap = 16`, `font_weight = "medium"`, `icon_size = 16`, `pill.height = 22`, `pill.radius = 6`, and `[themes.opencode]` overrides for the colours above. It will still use layer-02 (not layer-03) for the active fill and won't have the rim until a new token/key exists. The goal is for `theme = "opencode"` alone to produce the preset via `ThemeStyleOverrides`.

**Why 28 pt?** It is the Anomaly compact-row token (28), gives the 13-pt medium text and 16-pt icons room to breathe, and still costs less top space than the stock macOS menu bar setup. If preserving the 22-pt default geometry matters more, keep 22/18 — the token/typography ideas still stand.

### 6.4 Direction C — Capsule rail (experimental)

*Spaceman HUD × Hex capsules: no full-width slab, just discrete capsules on the desktop.*

| Element | Spec |
|---|---|
| Bar | `style = "pills"`, 32 pt, `padding 12`, `gap 8` (= Hex `overlay_dock::GAP`), no blur; top loss = 36 pt with `gaps.top = 32`. |
| Capsules | 28 pt tall, `radius 14` (= Hex `CAPSULE.radius` / `h/2`), `padding_x 4`, 1-pt hairline border (`#303036` dark / `#0000001a` light), fill `#161618` dark / `#f7f7f8` light. |
| Active workspace | Concentric capsule chip inset 4 → 20 pt tall, radius 10 (`14 − 4`); fill white 10% / black 8%; label accent ink `#8cb8ff` / `#2558b8`. |
| Layout | `left = [["workspaces"], ["now_playing"]]`, `right = [["front_app", "battery", "clock"]]`; each capsule holds one module group, so an empty module drops its capsule. Status modules get `padding_x = 6` inside capsules. |
| Motion | none |

Requires a new `[pill] active_inset` (or equivalent) and a built-in style preset; without it, the active marker fills the whole capsule height and its rounded ends kiss the capsule ends. It is a cool Spaceman/Hex power-user look, but taller and busier than the native default. **Verdict: park as a milestone-5 experiment or a documented recipe over `style = "pills"`.**

### 6.5 Comparison

| | **A · Native+** | **B · OpenCode Bar** | **C · Capsule rail** |
|---|---|---|---|
| Bar / pill height | 22 / 18 | 28 / 22 | 32 / 28 |
| Surface | system blur, no bar hairline | charcoal/white glass at 92% + 1-px hairline | flat dark/light capsules + 1-px rim |
| Padding / gap | 12 / 16 | 16 / 16 | 12 / 8 |
| Type | SF 13 regular; app bold | SF 13 medium; app semibold | SF 13 regular; app/clock medium |
| Active workspace | native mono capsule, radius 6 | neutral capsule + steel-blue ink (or filled steel blue) | concentric capsule marker, steel-blue ink |
| Accent budget | unspent | 1 ink (or 1 filled mark) | ink only |
| Top loss vs 33-pt stock | −7 | −1 | +3 |
| Works with config only? | yes (plus token/layout polish) | preview only; final needs preset + token | no; needs `active_inset` |
| Main risk | still reads "just macOS" to some | heavy in light mode if fill/opacity drift | height and capsule noise |

### 6.6 Recommended roadmap

Re-check every phase with `rebar snapshot --dark --light` and `rebar bench 60`.

**Phase 0 — Truth and safety (low risk, highest payoff).**
1. Update SPEC drift: Goal 3 wording, `opencode` table, active token name, radius/gap exceptions, carbonfox light/dark decision.
2. Add a contrast test (Swift Testing) for every text/background pair in each built-in preset and both appearances: 13-pt text ≥ 4.5:1, symbols/dots ≥ 3:1, and CVD separation ≥ 0.045 ΔE_OK for the success/warning/danger inks. Port only the maths needed, not a full OKLab system.
3. Fix `opencode` light warning/success and `text_faint`; raise `system.text_faint` to 55%; fix `carbonfox.text_muted` and its active token. Decide whether carbonfox is a documented always-dark terminal flavour or gets light tokens.

**Phase 1 — Optical polish (S, theme-agnostic).**
4. Clock date/time gap; workspace inactive-label spacing and stable left inset; workspace app icons follow `icon_size`; module weight reaches SF Symbols.
5. Low battery icon + text; paused now-playing differentiation; offline Wi-Fi colour/state; error badge as a compact neutral capsule with icon (and avoid the 108-pt clock jump).
6. Pill/capsule borders at `1/scale`; opencode active capsule gets a selected token (`layer-03`) + top-lit rim; add the optional `pill_bg_selected` token.
7. Named-font `.medium` and `tnum`, or document the limitation.

**Phase 2 — Presets (M).**
8. Generalise `ThemeStyleOverrides` beyond carbonfox; give `opencode` the Direction B style overrides and Anomaly tokens (steel-blue accent, status inks, layer-03 selected, `#9a9a9a/#666666` faint).
9. Wire `accent`/`on_accent` via `[pill] active = "quiet" | "filled"` or remove them; rename `pill_bg_hover` → `pill_bg_selected` in the schema (with a compatibility alias if needed).
10. Decide whether Capsule rail is a preset or just a documented recipe.

**Phase 3 — Motion and accessibility (M, optional).**
11. Observe `accessibilityDisplayShouldReduceTransparency`: when set, skip the `.menu` blur and draw an opaque bar (using `bg_base`).
12. Observe `accessibilityDisplayShouldReduceMotion`: skip positional animation; only 0.15 s opacity fades. Add one-shot fade for appearing/disappearing pills/error badge. Only consider a 0.18–0.20 s capsule slide if `rebar bench 60` on two displays stays within 20 MB / 0.1% CPU; keep it off under Reduce Motion.

**Phase 4 — Verification and documentation.**
13. Snapshot matrix: `{system, opencode, carbonfox}` × `{dark, light}` × `{default, all modules, pills, invalid config}`; one and two displays; light and dark wallpapers. Cache golden text/rect hashes if you want drift detection.
14. Update SPEC §3 decisions (25–30), §6.1 example and config tests, §7 tables, §8 CLI help/README wording, AGENTS.md verification note if needed. Run `scripts/check`.

### 6.7 Acceptance checks

- Every 13-pt text role clears 4.5:1 on the surface it actually draws on, in both appearances, including the 92%-alpha bar over worst-case wallpaper.
- At most one accent-bearing element per bar; status colour on text only when it means low battery / config error / offline.
- No off-scale geometry without a written reason; `bar.gap`, `pill.radius`, chip padding and workspace gaps are named values.
- No new dependency or bundled font; no continuous timers/animations; `rebar bench 60` within 20 MB / 0.1% CPU; all sources under 400 lines.
- Dark and light snapshots for every built-in theme inspected and committed with the change.

---

## 7. Guardrails

- **Do not bundle Inter or OpenMono for v1.** Inter Variable is ~854 KB, OpenMono Regular ~533 KB (+ Bold 526 KB + Icons 2 MB). Registering a font with CoreText adds mapped pages and glyph caches against an unmeasured 20 MB ceiling, for a cosmetic gain over SF Pro 13. If ever tested, use Inter Variable alone and measure.
- **Do not make rebar look like Rune Desktop.** No sidebar/panel shell, 8-pt insets, 10-pt modals, glass shaders, hover-peek, tab strips or keycaps at 22 pt.
- **Do not import the studio site.** Brush logo, acid lime, autoplay sound and oversized display type are brand/campaign layers.
- **Do not add a setting for every taste.** Every new key touches ConfigTypes, ConfigLoader, ConfigSerialize, SPEC §6.1/§6.2, tests and validation; add one only when a preset cannot express the design.
- **Do not let animation become decoration.** No idle pulses, shimmers, spinners or rolling digits; event-driven one-shots only.
- **Do not trust the snapshot for blur or shadows.** It cannot capture the window server's `.menu` material; verify the real bar with the native blur in live use before finalizing light-mode opacities.

---

## 8. Open decisions for you

1. **Default stays Native+?** Recommendation: yes. It preserves decision 30's native character and only refines it.
2. **`gap 14 → 16` and 55% faint as default changes?** They improve scale/legibility but change the tuned look; if you prefer tighter, 12 and 50% are the alternatives.
3. **Radius wording:** call the active object a pill at radius 6 (ladder value) or a true capsule at `h/2` (9 at 18 pt, 11 at 22 pt)? Pick one and use the word consistently.
4. **OpenCode Bar geometry:** 28/22 with 16/16 padding or a compact 22/18 variant? And quiet neutral capsule + steel-blue ink (recommended) vs filled steel-blue capsule?
5. **Should built-in presets carry geometry** (as carbonfox does), so `theme = "opencode"` is one line and overrides only values still at default?
6. **Error badge:** keep it at the far right, move it to the empty centre, or make it icon-only when space is tight? Should it fade in?
7. **Carbonfox:** fix with light tokens, or keep as an intentional always-dark terminal/HUD flavour with legible muted text?
8. **Motion:** is instant snapping the deliberate identity of the bar (like Hex's "select at once"), or do you want one-shot fades/capsule slide where the CPU budget allows?

---

## Appendix A — the research swarm

20 subagents on `opencode-go/deepseek-v4.1-flash`, each with a distinct brief; findings were cross-checked against the source files and rebar's own code/snapshots.

| # | Focus | Main contribution |
|---|---|---|
| 1 | Anomaly corpus map | 110 public repos, canonical docs/tokens/screenshots, what is private (`abattoir`, `msg-bot`). |
| 2 | OpenCode UI tokens | v2 semantic layers, state groups, radii/type/elevation, desktop-vs-TUI splits. |
| 3 | OpenCode Desktop visual grammar | Recessed sidebar + raised panel, 8-pt inset/10-pt radius, header/sidebar/composer metrics, neutral selection. |
| 4 | OpenCode TUI / OpenTUI | Tonal hierarchy, one-cell glyphs, `·` separators, keyboard hint pairs, width priority ladder. |
| 5 | Rune design docs | `PLAN.md` tenets, Kit schema, OKLab derivation, headless gallery/golden verification. |
| 6 | `rune-kit` components | Built-in metrics for buttons, inputs, menus, tabs, list rows; overlay states; focus rules. |
| 7 | Spaceman design system + native UI | 4-pt scale, rails, radius proof table, token-ratchet, HUD capsule, native status item. |
| 8 | Anomaly brand and web | Studio site vs product pages; OpenCode brand guide; logo/type/spacing/motion, copy tone. |
| 9 | Hex HUD / overlays | Capsule grammar, always-dark HUD, dot-scope materials, phase colour temperature, spring tokens. |
| 10 | Darkline PDF reader | Same kit + per-app Verdigris accent; primary/accent split; error pill not filled red. |
| 11 | Shared `anomaly-rune-ui` | Steel-blue accent, status inks/washes/rims/signals, contrast + CVD gates, density profiles, surface levels. |
| 12 | Theme JSON deep dive | Full v2 dark/light values, contrast calculations, stale/weak token flags for rebar. |
| 13 | Typography and iconography | Inter/OpenMono/IBM Plex Mono usage, 440/530 weights, tracking, `tnum`, icon grids, why SF Pro 13 suits rebar. |
| 14 | Motion, elevation, materials | Motion token table, surface/elevation recipes, energy-aware rebar feedback rules. |
| 15 | Colour science | OKLab/OKLCH derivation, neutral ladder vs layering, status material maths, test gates. |
| 16 | rebar visual audit | Measured snapshots of all presets, contrast values, geometry measurements, gap ranking. |
| 17 | rebar feasibility | File-level implementation slices, schema cost, line-budget constraints, SPEC decisions needed. |
| 18 | Cross-product synthesis | Nine-to-ten invariants, what is not shared, position on native vs branded preset. |
| 19 | External perception and critique | HN/issues/press evidence: praise themes, contrast/accessibility/churn risks, interviews. |
| 20 | Redesign directions | Native+, OpenCode Bar, Capsule rail; proposed tokens, geometry and phased rollout. |

---

## Sources

### Anomaly design corpus

- Spaceman design system: https://github.com/anomalyco/spaceman/blob/dev/docs/design-system.md
- Spaceman layout tokens: https://github.com/anomalyco/spaceman/blob/dev/agent/src/controls/tokens.rs
- Spaceman HUD pill: https://github.com/anomalyco/spaceman/blob/dev/agent/src/hud/pill.rs
- Hex design system: https://github.com/anomalyco/hex/blob/dev/docs/design-system.md
- Hex HUD: https://github.com/anomalyco/hex/blob/dev/src/rune_hud.rs
- `anomaly-rune-ui` README: https://github.com/anomalyco/anomaly-rune-ui/blob/main/README.md
- `anomaly-rune-ui` colour system: https://github.com/anomalyco/anomaly-rune-ui/blob/main/crates/anomaly-rune-ui/src/color.rs
- `anomaly-rune-ui` theme / `Paint` / density: https://github.com/anomalyco/anomaly-rune-ui/blob/main/crates/anomaly-rune-ui/src/theme.rs
- `anomaly-rune-ui` profiles: https://github.com/anomalyco/anomaly-rune-ui/blob/main/crates/anomaly-rune-ui/src/theme/profiles.rs
- `anomaly-rune-ui` surfaces: https://github.com/anomalyco/anomaly-rune-ui/blob/main/crates/anomaly-rune-ui/src/surface.rs
- `anomaly-rune-ui` motion: https://github.com/anomalyco/anomaly-rune-ui/blob/main/crates/anomaly-rune-ui/src/motion.rs
- Rune plan: https://github.com/anomalyco/rune/blob/dev/PLAN.md
- Rune OpenCode theme tokens: https://github.com/anomalyco/rune/blob/dev/themes/opencode/assets/theme.json
- Rune theme mapping: https://github.com/anomalyco/rune/blob/dev/themes/opencode/src/lib.rs
- Rune kit README: https://github.com/anomalyco/rune/blob/dev/crates/rune-kit/README.md
- Rune kit token schema: https://github.com/anomalyco/rune/blob/dev/crates/rune-kit-core/src/tokens/kit.rs
- OpenCode v2 colors: https://github.com/anomalyco/opencode/blob/dev/packages/ui/src/styles/tokens/colors.css
- OpenCode v2 theme: https://github.com/anomalyco/opencode/blob/dev/packages/ui/src/styles/tokens/theme.css
- OpenCode component/type styles: https://github.com/anomalyco/opencode/blob/dev/packages/ui/src/styles/theme.css
- OpenCode site design rules: https://github.com/anomalyco/opencode/blob/dev/services/site/DESIGN.md
- OpenCode desktop theme asset: https://github.com/anomalyco/opencode/blob/dev/packages/desktop/apps/desktop/assets/theme.json
- OpenCode TUI v2 theme: https://github.com/anomalyco/opencode/blob/dev/packages/tui/src/theme/assets/v2/opencode.json
- OpenCode brand guide: https://opencode.ai/brand.md
- OpenCode site: https://opencode.ai
- OpenTUI: https://github.com/anomalyco/opentui
- Darkline design rules: https://github.com/anomalyco/darkline/blob/dev/DESIGN.md
- Darkline desktop chrome: https://github.com/anomalyco/darkline/blob/dev/apps/desktop/src/chrome.rs
- Darkline theme colour: https://github.com/anomalyco/darkline/blob/dev/apps/desktop/src/theme_color.rs
- Anomaly studio site: https://anoma.ly

### rebar

- `SPEC.md`, `AGENTS.md`, `scripts/check`
- `Sources/Rebar/Config/Themes.swift`
- `Sources/Rebar/Core/Model.swift`
- `Sources/Rebar/Core/ModuleSupport.swift`
- `Sources/Rebar/Config/ConfigTypes.swift`
- `Sources/Rebar/Render/{BarRenderer,BarLayout,TextRenderer,BarPanel}.swift`
- `Sources/Rebar/Modules/{WorkspacesModule,ClockModule,FrontAppModule,NowPlayingModule,BatteryModule,WifiModule}.swift`
- `Sources/Rebar/App/Snapshot.swift`

### External commentary and criticism

- HN: "OpenCode looks beautiful to me…" — https://news.ycombinator.com/item?id=49935094
- HN: "OpenCode is the best behaved TUI i've seen by far" — https://news.ycombinator.com/item?id=49354348
- HN: "the UI is beautiful" — https://news.ycombinator.com/item?id=47597933
- HN: Hex launch comments — https://news.ycombinator.com/item?id=50541897, https://news.ycombinator.com/item?id=50542255, https://news.ycombinator.com/item?id=50542390
- HN: Rune rewrite / "native" critique — https://news.ycombinator.com/item?id=50946813, https://news.ycombinator.com/item?id=50949566
- OpenCode issue #37428 (dark contrast / small type): https://github.com/anomalyco/opencode/issues/37428
- OpenCode issue #38062 (UI density / eye strain): https://github.com/anomalyco/opencode/issues/38062
- OpenCode issue #52028 (blue user bubbles vs calm surfaces): https://github.com/anomalyco/opencode/issues/52028
- OpenCode issue #72299 (screen-reader regression after Rune rewrite): https://github.com/anomalyco/opencode/issues/72299
- shadcn.io design catalogue entry for OpenCode: https://shadcn.io/design/opencode
- Kent C. Dodds, "Product sense, restraint, and OpenCode with Dax Raad": https://kentcdodds.com/chats/07/01/product-sense-restraint-and-opencode-with-dax-raad
- OpenCode 2.6 Rune-swap review: https://dev.to/abdalrohman/opencode-ditched-electron-for-its-own-rust-ui-framework-should-anyone-trust-rune-2m3g
