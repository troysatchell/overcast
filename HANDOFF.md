# Handoff — `Flatpage` (Free Kindle-Like Paper Display App)

**Created:** 2026-12-31 · **Target Repo:** `/Users/troy/repos/flatpage` · **Status:** Ready to scaffold (greenfield)  
**Working Codename:** `Flatpage` *(reversible — rename anytime before release)*  
**Verified Local Toolchain:** macOS `26.5.1` (Apple Silicon), `/Applications/Xcode.app`, `Apple Swift 6.3.3`  
**Budget & Distribution:** \$0 dependencies, 100% local, open/personal free app (no accounts, no telemetry, direct-signed `.app` on macOS; Xcode/TestFlight/personal device build on iOS).

---

## 1. Plain-English Goal

Build our own free macOS + iPhone app that makes glowing glass displays feel as **flat, calm, and paper-like as a Kindle** — killing "staring into a flashlight" glare without turning everything into an ugly yellow blue-light filter or blurring small text.

---

## 2. Why Most Tint Apps Feel Fake (Core Optical Model)

Real E-Ink (Carta 1300) feels calm because its contrast ratio is ~15:1–20:1, not 1000:1+: whites are light matte gray (~78% reflectance) and blacks are soft charcoal (~5% reflectance), with fine surface texture and low chroma. `Flatpage` replicates four optical levers together:

| Lever | What It Does | Why It Matters |
| :--- | :--- | :--- |
| **1. Highlight Ceiling (White-Point Clamp)** | Caps max luminance (`0.72–0.90` instead of `1.0`) | Kills harsh `#FFFFFF` backlight glare — the #1 source of eye strain |
| **2. Ink Floor Lift** | Lifts pure `#000000` to soft charcoal (`0.03–0.07`) | Replaces sterile OLED/LCD contrast punch with ink-on-paper flatness |
| **3. Perceptual Desaturation** | `0%` (Carta mono) → `35%` (Colorsoft muted) → `100%` | Removes glossy UI/web color fatigue while keeping text contrast sharp (`Rec. 709` luma) |
| **4. Pixel-Aligned Paper Grain + Paper Base** | High-frequency procedural fiber noise (`1–5%` opacity) + subtle paper stock warmth | Breaks up sterile uniform LED glow without softening 11–13pt typography |

### Default Shipped Presets

| Preset | White Cap | Black Floor | Saturation | Warmth | Paper Grain | Feel |
| :--- | :---: | :---: | :---: | :---: | :---: | :--- |
| **Carta Day** *(default)* | `0.84` | `0.04` | `0%` | Neutral-cool (`6000K`) | `3%` | Classic Kindle daylight paper |
| **Warm Paperback** | `0.80` | `0.05` | `15%` | Warm cream (`4500K`) | `4%` | Soft novel stock, slight color hints |
| **Colorsoft** | `0.85` | `0.03` | `35%` | Soft warm (`5200K`) | `2.5%` | Muted pastel e-ink for web/docs/code |
| **Night Ink** | `0.58` | `0.06` | `0%` | Amber (`3400K`) | `3%` | Low-luminance bedtime reading |

---

## 3. Architecture & Hard Platform Guardrails

> [!IMPORTANT]
> **Reversible Scope Decision (Flagged):** Ship **Phase 1 (macOS Menu-Bar App)** end-to-end first so Troy has a daily-driver Mac app immediately, then build **Phase 2 (iPhone Safari Web Extension + Native Reader + Shortcuts System-Mode Pack)** sharing `FlatpageCore` presets and shader math.

```mermaid
flowchart LR
    Core["FlatpageCore (SwiftPM) - Presets, LUT Math, Shaders"]
    Core --> Mac["Phase 1: FlatpageMac - Menu-Bar Global Overlay"]
    Core --> iOS["Phase 2: FlatpageiOS - Reader, Safari Ext, Shortcuts"]

    Mac --> LUT["CGSetDisplayTransferByTable - White Cap & Black Floor"]
    Mac --> Metal["Click-Through NSWindow + Metal - 0% Idle Grain"]
    Mac --> Desat["Desaturation Track - Verified in Phase 0 Spike"]

    iOS --> Safari["Safari Web Extension - Any Website in Safari"]
    iOS --> Reader["SwiftUI + Metal Reader - MD, PDF, EPUB, URLs"]
    iOS --> Shortcut["Guided Shortcuts Pack - System Reduce White Point"]
```

### Phase 1: macOS System-Wide Menu-Bar App (`FlatpageMac`)
1. **Per-Display Click-Through Overlay (`NSWindow` + `MTKView`):**
   - One borderless, transparent `NSWindow` per `NSScreen` (supports built-in + external displays independently, including SpareMonitor setups).
   - `window.ignoresMouseEvents = true` (zero click/scroll interception).
   - `window.level = .screenSaver` (stays above standard apps & menu bar without blocking macOS Touch ID / password prompts).
   - `window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]`.
   - `window.sharingType = .none` — **screenshots, Zoom, Loom, and screen captures stay 100% clean and untinted.**
   - **0% Idle GPU:** `MTKView.isPaused = true` and `enableSetNeedsDisplay = true`. Render the procedural paper-fiber Metal texture **once** on preset/slider/resolution change — zero 60fps loop, zero battery drain.
2. **Display Luminance & Warmth Engine (`CGSetDisplayTransferByTable`):**
   - Generates 256-entry RGB gamma tables implementing `out = blackFloor + pow(in, gamma) * (whiteCap - blackFloor) * channelTint`.
   - Re-applies cleanly on display wake (`NSWorkspace.screensDidWakeNotification`) and display reconfiguration (`CGDisplayRegisterReconfigurationCallback`).
   - **Crash-Safe Restore Guarantee:** Calls `CGRestoreAllDisplayColorSettings()` on toggle-off, `applicationWillTerminate`, `SIGTERM`/`SIGINT` handlers, and via a tiny launch-state flag so a crash can never strand a display dimmed or tinted.
3. **Zero Screen Recording Permission:**
   - Do **not** capture screen frames (`ScreenCaptureKit` / `CGWindowListCreateImage`) to process pixels — that adds latency, burns battery, and triggers persistent purple menu-bar recording badges.
4. **Smart Daily-Driver UX:**
   - Native `MenuBarExtra` popover (~300px wide): master toggle, 4 preset pills, 4 live sliders (White Cap, Saturation, Warmth, Grain), per-display checkboxes.
   - Global hotkey (`⌘⇧P` default, customizable) via `Carbon` `RegisterEventHotKey` or `KeyboardShortcuts` SwiftPM package (no Accessibility permission needed for standard hotkeys).
   - **Per-App Auto-Rules** (via `NSWorkspace.didActivateApplicationNotification`, zero permissions):
     - *Auto-Pause list* (default: Figma, Photoshop, Lightroom, Final Cut, DaVinci Resolve, IINA/VLC).
     - *Auto-Enable list* (optional mode: Safari, Chrome, Arc, Books, Kindle, Obsidian, Preview, PDF Expert).
   - Launch at login via `SMAppService.mainApp`.

### Phase 2: iPhone Companion (`FlatpageiOS`) — Respecting iOS Sandbox Limits

> [!WARNING]
> **Hard iOS Platform Constraints (Do Not Fight These):**
> - iOS forbids third-party apps from drawing click-through overlays over other apps.
> - iOS has **no public API** to read or write system `Reduce White Point` or `Color Filters`.
> - Therefore, cover all three iPhone reading surfaces cleanly with the right native mechanism for each:

1. **Web Articles Anywhere (`FlatpageSafariExtension`):**
   - Bundled Safari Web Extension injects a lightweight stylesheet + fixed `pointer-events: none` SVG paper-grain overlay onto any site: luminance ceiling + black floor lift + adjustable desaturation + warm stock + optional clean serif reading width. One tap from Safari's extension button, with per-domain toggle.
2. **Books, Markdown & Docs (`FlatpageiOS` Native Reader):**
   - Opens `.md`, `.txt`, `.pdf`, `.epub` from Files / iCloud Drive (e.g., reading Troy's local Markdown chapters directly) plus Share Sheet URL capture (Readability-style cleanup).
   - Renders inside SwiftUI with the **shared Metal paper shader** + an **in-app sub-minimum white-point dimmer** (works independently of system Reduce White Point).
3. **Other Native Apps like Kindle / X / Substack (Guided Shortcuts Pack):**
   - Built-in 30-second setup card + downloadable `.shortcut` template that wires iOS's native **Reduce White Point (80%) + Grayscale Color Filter + Night Shift** to auto-trigger on App Open / Close.

---

## 4. Phase 0 Spike — De-Risk macOS 26.5.1 Before Building UI (First 15 Min)

Before writing the full UI, run a tiny standalone Swift smoke test on this exact Mac (`macOS 26.5.1`) to lock two OS-version-sensitive behaviors:

1. **Gamma LUT Check (`CGSetDisplayTransferByTable`):**
   - Verify that clamping max table output to `0.80` and lifting min output to `0.04` visibly flattens the built-in display and external monitors, and that `CGRestoreAllDisplayColorSettings()` restores cleanly (note interaction with Night Shift / True Tone / HDR XDR modes).
   - *Fallback if XDR/HDR blocks LUT on a display:* Apply multiplicative darken + black-floor lift inside the Metal `NSWindow` overlay so white-point flattening still works identically.
2. **Continuous Desaturation Track Check (0–100% slider):**
   - **Test Track A (Backdrop Filter):** Test whether a transparent click-through `NSWindow` with a Core Image `CIColorControls` backdrop filter (`layer.backgroundFilters` / private SkyLight `CGSWindowFilter` if non-App-Store) smoothly desaturates live windows behind it on macOS 26.5.1.
   - **Test Track B (Public Grayscale Toggle):** Verify `CGDisplayForceToGray` / Universal Access grayscale toggle behavior.
   - **Lock Decision:** Record which track works cleanly on macOS 26.5.1 in `docs/SPIKE_NOTES.md`. If continuous backdrop desaturation works cleanly without flicker or permissions, wire the continuous 0–100% slider; otherwise ship crisp binary Grayscale toggle + LUT warmth/flatness + Metal grain cleanly (never ship a broken slider).
3. **Overlay Visibility Check:**
   - Verify `sharingType = .none` hides the overlay in `screencapture` while remaining visible over fullscreen Spaces and Mission Control transitions.

---

## 5. Target Repo Structure (`/Users/troy/repos/flatpage`)

```text
flatpage/
├── HANDOFF.md
├── docs/
│   └── SPIKE_NOTES.md                # Phase 0 macOS 26.5.1 API findings
├── Packages/
│   └── FlatpageCore/                 # Shared SwiftPM package (macOS + iOS)
│       ├── Package.swift
│       └── Sources/FlatpageCore/
│           ├── PaperPreset.swift     # Presets + parameter bounds
│           ├── GammaCurve.swift      # Pure 256-entry RGB LUT math (unit-tested)
│           └── Shaders/
│               └── PaperGrain.metal  # Seamless pixel-aligned procedural fiber shader
├── FlatpageMac/                      # Phase 1: Native macOS menu-bar app
│   ├── App/FlatpageMacApp.swift      # MenuBarExtra + app lifecycle + crash-safe restore
│   ├── Engine/
│   │   ├── DisplayManager.swift      # Multi-display NSScreen tracking + wake hooks
│   │   ├── OverlayWindowController.swift  # Click-through Metal NSWindow
│   │   ├── GammaController.swift     # CGSetDisplayTransferByTable + safe restore
│   │   └── AppRuleMonitor.swift      # Auto-pause / auto-enable per frontmost bundle ID
│   └── UI/
│       └── MenuBarPopoverView.swift  # Tight, calm monochrome controls
├── FlatpageiOS/                      # Phase 2: iPhone Reader + Shortcuts Guide
│   ├── Reader/                       # MD / PDF / EPUB / URL reader + Metal paper view
│   └── ShortcutsGuide/               # 1-tap system Reduce White Point + Grayscale setup
└── FlatpageSafariExtension/          # Phase 2: Shared iOS + macOS Safari paper filter
    └── Resources/                    # manifest.json, content.js, paper.css, popup.html
```

---

## 6. Ordered Build Milestones & Definition of Done

### Milestone 0 — Init & Phase 0 API Spike
- [ ] `git init` in `/Users/troy/repos/flatpage` and build a minimal CLI/Swift spike verifying Gamma LUT, Desaturation Track A vs. B, and `sharingType = .none` on macOS 26.5.1.
- [ ] Document empirical results in `docs/SPIKE_NOTES.md`.

### Milestone 1 — `FlatpageCore` + macOS Optical Engine
- [ ] Implement `PaperPreset`, `GammaCurve` (with unit tests verifying monotonicity, bounds `[blackFloor, whiteCap]`, and identity LUT at neutral settings), and `PaperGrain.metal` (high-frequency organic grain + subtle paper warmth, `enableSetNeedsDisplay = true`).
- [ ] Implement `DisplayManager`, `OverlayWindowController` (multi-monitor, click-through, `sharingType = .none`), and `GammaController` (wake re-apply + crash-safe restore).

### Milestone 2 — macOS Menu-Bar App & Daily-Driver Polish
- [ ] Build compact, anti-slop `MenuBarExtra` popover (master toggle, 4 preset chips, sliders, per-display checkboxes, App Rules panel, Launch at Login).
- [ ] Wire global toggle hotkey (`⌘⇧P`) and `AppRuleMonitor` (auto-pause in Figma/Photoshop/video apps).
- [ ] Build & sign local `/Applications/Flatpage.app` install script (`scripts/build-mac.sh`).

### Milestone 3 — Live Verification Gate (macOS)
- [ ] Visually test on Troy's display against dense 11–13pt reading text (Safari article, Markdown file, PDF): confirm glare drops dramatically while text stays razor-sharp.
- [ ] Confirm **0% idle GPU** in Activity Monitor when overlay is active and static.
- [ ] Confirm fullscreen app switch, display sleep/wake, multi-monitor plug/unplug, `screencapture` invisibility, and clean color restore on quit (`⌘Q`) and `kill -TERM`.

### Milestone 4 — iPhone Companion & Safari Web Extension (Phase 2)
- [ ] Build `FlatpageSafariExtension` (works on both iOS Safari and macOS Safari) with the 4 matching presets + per-domain toggle.
- [ ] Build `FlatpageiOS` minimal reader (Markdown/PDF/EPUB/URL) using `FlatpageCore` + `PaperGrain.metal` + in-app white-point dimmer + Shortcuts System-Mode onboarding card.
- [ ] Verify in Xcode Simulator & on Troy's physical iPhone.

---

## 7. Anti-Slop & Quality Rules for the Next Agent

- **Text crispness is sacred:** Never blur underlying pixels or use low-res tiled noise. Grain opacity defaults stay `2–4%` (hard ceiling `10%`).
- **Zero idle burn:** Never run a 60fps/120fps `CVDisplayLink` / Metal draw loop for a static texture.
- **Never strand the user's screen:** Every exit path (normal quit, toggle off, exception/signal) must restore `CGRestoreAllDisplayColorSettings()`.
- **No unnecessary permissions:** Zero Screen Recording, zero Microphone/Camera, zero network calls.
- **Calm, native UI:** Monochrome minimalist popover (feels like a precision optical instrument, not a flashy SaaS dashboard).

---

## 8. Copy-Paste Kickoff Prompt for Next Session

> Open `/Users/troy/repos/flatpage` and read `HANDOFF.md`. Execute Milestone 0 first (run the macOS 26.5.1 API spike to verify `CGSetDisplayTransferByTable`, the cleanest desaturation track, and `sharingType = .none`, and log results in `docs/SPIKE_NOTES.md`), then proceed straight through Milestones 1–3 to ship a working, local `/Applications/Flatpage.app` menu-bar app with 0% idle GPU and crash-safe display restore. Flag any OS quirks you hit in the spike before locking the desaturation slider.
