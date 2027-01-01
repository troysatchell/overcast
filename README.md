# Overcast

**Your glowing glass displays, turned into calm matte paper.**

Overcast is a free, 100% local, zero-telemetry macOS and iPhone display & reading suite built around visual ergonomics and circadian optics. Instead of slapping an orange blue-light tint over a harsh screen, Overcast reshapes the four physical properties that make emissive displays exhausting — **peak highlight luminance**, **contrast ratio**, **surface uniformity**, and **spectral blue/flicker load** — while keeping 11–13pt typography razor-sharp at **0% idle GPU**.

> **Try the "Peek" test:** Use Overcast for 10 minutes in `Paper` mode, then press `⌃⌥⌘⎋` (*True-Color Peek*) for one second. Most people are genuinely shocked at how much raw flashlight brightness their display was blasting into their eyes.

---

## Why Modern Screens Hurt Your Eyes (The Science)

Most eye-comfort tools only shift color temperature warmer. That helps melatonin at night, but it does almost nothing for daytime eye fatigue, headaches, dry eyes, or sensory overload.

Physical printed paper and E-Ink (Carta) feel effortless to read for hours because their **optical physics** are fundamentally different from a backlit OLED or LCD:

| Property | Standard Glossy Display | Printed Paper / E-Ink | What Overcast Does |
| :--- | :--- | :--- | :--- |
| **Contrast Ratio** | `1,000:1` – `1,000,000:1` | `~15:1` – `20:1` | Clamps highlight ceiling (`0.82–0.85`) and lifts pure black (`#000000`) to soft charcoal (`0.03–0.06`) |
| **Peak White Output** | `100%` emissive `#FFFFFF` glare | `~78%` diffuse matte reflectance | Because display gamma is nonlinear ($\text{luminance} \approx \text{signal}^{2.2}$), clamping whites to `0.82` cuts emitted peak white light by **~35%** while keeping midtones crisp |
| **Surface Texture** | Uniform specular LED glass | Micro-textured organic fiber scatter | Pixel-aligned procedural Metal grain (10 paper & fabric stocks) breaks up sterile glow without blurring text |
| **Color Chroma** | High-saturation UI & feeds | Low-chroma ink / pastel | Per-display continuous desaturation (`0%` Carta mono → `35%` Colorsoft → `100%`) |
| **Dimming & Shimmer** | Low-duty-cycle PWM + temporal dithering | Static reflective ink | Keeps hardware backlight high and dims cleanly in software via RGB LUT + optional Apple Silicon dither disable |
| **Evening Spectrum** | Heavy `446–477 nm` blue peak | Warm lamp reflectance | Automatic circadian shift: `Paper` (day) → `Sunset`/`Amber` (evening) → `Ember`/`Deep Red` (>95% blue stripped at night) |

---

### Five Evidence-Backed Mechanisms

*Overcast makes no medical claims — it applies established visual ergonomics, optics, and circadian physiology directly to your display pipeline.*

#### 1. Contrast Attenuation & Highlight Ceiling
Staring at `1000:1+` contrast white-and-black pages forces continuous pupillary constriction and accommodation effort. Bringing screen contrast closer to natural paper (~15:1–20:1) reduces subjective glare and visual fatigue without sacrificing text legibility [[1]](#references)[[3]](#references).

#### 2. Matte Surface Diffusion & Blink-Rate Normalization
Intense, high-glare emissive displays suppress spontaneous blinking — studies show blink rate can drop from **~22 blinks/min at rest to ~7 blinks/min** at a monitor, accelerating tear evaporation and "computer eye" [[2]](#references)[[5]](#references). Diffusing specular uniformity with a subtle matte surface layer reduces visual noise and helps normalize comfortable viewing [[3]](#references)[[4]](#references).

#### 3. Circadian Spectral Protection (Melanopsin 446–477 nm)
Human circadian photoreceptors suppress melatonin most strongly around **446–477 nm** blue light [[7]](#references). Reading on an emissive, blue-enriched screen in the evening suppresses melatonin, delays the circadian clock, and reduces next-morning alertness compared to a printed book [[6]](#references). Overcast's offline solar schedule shifts automatically from neutral paper in daylight to warm `Amber`, dim `Ember`, and near-zero-blue `Deep Red` late at night.

#### 4. Reduced Backlight Flicker (PWM) & Temporal Dithering
Many LCD monitors lower brightness by rapidly cycling the backlight off and on (pulse-width modulation), and modern panels use frame-to-frame temporal dithering to simulate extra color depth. Even when consciously invisible, flicker is linked to visual discomfort, eyestrain, and headaches in sensitive viewers [[8]](#references). Overcast's **Flicker-Free Mode** keeps hardware backlight high and dims smoothly in software via the display's 256-entry RGB transfer table — working even on non-DDC external monitors — and includes a toggle to disable Apple Silicon temporal dithering (`IOMobileFramebuffer` `enableDither`).

*(Honest hardware note: Apple's Mini-LED Liquid Retina XDR MacBook Pros use fixed ~14.9 kHz hardware PWM that no software can turn off completely, though higher hardware brightness with software dimming still reduces modulation depth; external LCD monitors benefit most directly.)*

#### 5. Perceptual Desaturation & Calm Attention Ergonomics
Hyper-saturated badges, feeds, and animations are engineered to pull gaze and increase sensory load. Reducing display chroma lowers daily compulsive screen time in controlled studies [[9]](#references) and is widely reported by people with ADHD or light sensitivity to dampen visual noise. Pairing low-chroma display modes with brief, deliberate friction pauses before distracting apps measurably reduces automatic app opens [[10]](#references).

---

## How the Optical Pipeline Works (Zero Bloat, Zero Permissions)

```mermaid
flowchart LR
    Core["FlatpageCore — Optical Math, Presets, Circadian Solar, Metal Shaders"]
    Core --> LUT["Per-Display 256-Entry RGB LUT (CGSetDisplayTransferByTable)\nWhite Cap · Black Floor · Warmth/Red · Software Dimming"]
    Core --> Desat["WindowServer Backdrop (CABackdropLayer + colorSaturate)\nContinuous 0–100% Per-Display Desaturation"]
    Core --> Grain["Click-Through Static Metal Overlay (MTKView isPaused=true)\n10 Paper Textures · 6 Desk Lamps · 0% Idle GPU"]
    Core --> iOS["Overcast iOS + Safari Web Extension\nReader · Notes · Ink Notebook · Shortcuts Pack"]
```

- **0% Idle GPU:** Static `MTKView` (`isPaused = true`, `enableSetNeedsDisplay = true`) renders the procedural fiber shader **once** per slider or resolution change — no 60/120fps render loop.
- **Zero Screen Recording Permission:** Never captures frames (`ScreenCaptureKit` is never used) — zero latency, zero purple menu-bar recording badge, zero network calls.
- **Clean Screenshots & Screen Shares:** Every overlay window sets `sharingType = .none`, so `screencapture`, Zoom, and Loom recordings stay 100% untinted.
- **Crash-Safe Hardware Restore:** Normal quit, toggle-off, `SIGTERM`/`SIGINT`, and dirty-crash launch recovery automatically restore `CGDisplayRestoreColorSyncSettings()`, original built-in brightness, temporal dithering, and grayscale state — Overcast can never strand your monitor dimmed or tinted.

---

## Features Built on Top of the Optics

### Display & Multi-Monitor Calibration
- **Independent Per-Display Tuning:** Different panels have completely different native brightness, gamma, and color casts (e.g., Mini-LED MacBook XDR + VA/IPS external monitors). Click any display pill (`All`, `Built-in`, or each external monitor) right in the Menu Bar or in **Settings → Apps & Displays** to calibrate **Mode**, **White Cap**, **Black Floor**, **Saturation**, **Warmth**, **Software Brightness**, **Texture**, and **Desk Lamp** independently. Overrides persist by monitor hardware identity across unplugs and reboots.
- **Daytime & Night Shift Profiles (Smooth Twilight Ramp):** Keep completely separate settings for **Daytime** (e.g., `Paper` or `Colorsoft`) and **Night Shift** (e.g., `Amber`, `Ember`, or `Deep Red` + optional Desk Lamp), with a 1-click **`Day | Night | Auto`** switcher in the menu bar (`⌘⇧N`), smooth 15–60 min sunrise/sunset twilight ramping across all connected monitors, and an optional late-night deepening stage.
- **10 Procedural Paper & Fabric Textures + Dual Light/Dark Profiles:** *Classic Matte*, *Cotton Paper*, *Whisper Weave*, *Sunbaked Parchment*, *Saddle Linen*, *Painter's Press*, *Mulberry Veil*, *Vellum Mist*, *Monastic Felt*, and *Carbon Ledger* (fine hairline rules for code & spreadsheets), with independent Light and Dark mode settings.
- **6 Desk Lamp Ambiances & Art Mode:** *Soft Candlelight*, *Midnight Oil*, *Nook Lantern*, *Gallery Spot*, *Golden Hour*, and *Quiet Aurora*; plus idle **Art Mode** that turns displays into framed museum pieces (5 styles, 22 procedural paintings + custom `~/Documents/Overcast/Gallery/`).
- **App Rules & Quick Escape:** Auto-pause in color-critical apps (Figma, Photoshop, Lightroom, Final Cut, DaVinci Resolve, IINA, VLC) or switch to allowlist mode; 1-click **True-Color Peek** (`⌃⌥⌘⎋`), quick **Snooze** (5m/15m/30m/1h), and Pause on Battery.

### Focus, Limits & Switchable Paper Home
- **Focus Sessions, Honest Screen Time & Keychain Lock:** Active screen time drops idle breaks (>60s); daily app limits include a once-a-day *"5 more minutes"* breathing pause; multi-browser website + subdomain blocking (Safari, Chrome, Arc, Brave, Edge, Vivaldi, Calm Browser + optional `/etc/hosts` sync); nightly Wind-Down with 15-min warning; and optional macOS Keychain passcode with a mandatory 10-minute cooldown before loosening rules.
- **Switchable Overcast Home (`⌘⇧H`):** Flip anytime between **Desktop Lite** (menu bar over standard macOS) and full-screen **Overcast Home** with a quiet ink backdrop, pinned apps, Now Playing, Universal Search (`⌘Space`), Recents card switcher (`⌃↑`), side-by-side Split Screen (`⌥Click`, draggable `20%–80%`), Paper Notifications drawer, Force Touch haptics, and 4 local-file apps stored openly in `~/Documents/Overcast/`:
  - **Books** (EPUB, PDF, Markdown, TXT, Saved Articles, reading position memory, `AA` typography, Highlights & Margin Notes)
  - **Notes** (real `.md` files editable in any editor)
  - **Notebook** (freehand ink canvas with pen/trackpad/mouse pressure & 4 paper templates)
  - **Calm Browser** (grayscale media, no CSS animations/autoplay, persistent Web Apps, 1-click Reading Mode for signed-in pages & Reddit, auto-import of downloaded EPUB/PDFs)

### iPhone Companion & Safari Web Extension
- Shared `FlatpageCore` Metal shaders and presets inside [OvercastiOS.xcodeproj](FlatpageiOS/OvercastiOS.xcodeproj): native EPUB/PDF/Markdown/URL reader with an in-app sub-minimum white-point dimmer, Markdown writer, Ink notebook, 30-second iOS Shortcuts System-Mode guide (Reduce White Point + Color Filters + Night Shift), and the bundled Safari Web Extension (`FlatpageSafariExtension/`).

---

## Quick Install (macOS)

Requires macOS 14+ (verified on macOS 26.5.1, Apple Silicon) and Xcode / Swift 6 toolchain. Zero external package dependencies.

```bash
git clone https://github.com/troysatchell/overcast.git
cd overcast
./scripts/build-mac.sh
open /Applications/Overcast.app
```

---

## Keyboard Shortcuts

| Shortcut | Action |
| :--- | :--- |
| `⌘⇧P` | Toggle Overcast paper display on / off |
| `⌘⇧N` | Switch between **Daytime** & **Night Shift** profiles |
| `⌃⌥⌘⎋` | **True-Color Peek** — instant bypass & return |
| `⌘⇧H` | Switch between **Overcast Home** and **Desktop Lite** |
| `⌘⇧A` | Launch **Art Mode** framed painting gallery |
| `⌃⌥⌘[` / `⌃⌥⌘]` | Software Brightness Down / Up (with paper OSD HUD) |
| `⌃↑` / `⌃↓` / `⌃←→` | Overcast Home: Recents cards / Go Home / Cycle open apps |
| `⌥Click` / `⌘Space` | Overcast Home: Split Screen (`20%–80%`) / Universal Search |

---

## References

1. Lin, Y.-T. et al. (2009). *Investigation of legibility and visual fatigue for simulated flexible electronic paper under various surface treatments.* Applied Ergonomics, 40(5), 922–928. [PubMed 19249744](https://pubmed.ncbi.nlm.nih.gov/19249744/)
2. Miyake-Kashima, M. et al. (2005). *The effect of antireflection film use on blink rate and asthenopic symptoms during visual display terminal work.* Cornea, 24(5), 567–570. [PubMed 15968162](https://pubmed.ncbi.nlm.nih.gov/15968162/)
3. Agarwal, S. et al. (2013). *Evaluation of the factors which contribute to the ocular complaints in computer users.* Journal of Clinical & Diagnostic Research, 7(2), 331–335. [PubMed 23543722](https://pubmed.ncbi.nlm.nih.gov/23543722/)
4. Schenkman, B. et al. (1999). *Glare from monitors measured with subjective scales and eye movements.* Displays, 20(1), 11–21. [ScienceDirect](https://www.sciencedirect.com/science/article/abs/pii/S0141938298000559)
5. Sindt, C. W. (2015). *Computer Vision Syndrome.* University of Iowa Health Care. [UIHC](https://uihc.org/health-topics/computer-vision-syndrome)
6. Chang, A.-M., Aeschbach, D., Duffy, J. F., & Czeisler, C. A. (2015). *Evening use of light-emitting eReaders negatively affects sleep, circadian timing, and next-morning alertness.* PNAS, 112(4), 1232–1237. [PubMed 25535358](https://pubmed.ncbi.nlm.nih.gov/25535358/)
7. Brainard, G. C. et al. (2001). *Action spectrum for melatonin regulation in humans: evidence for a novel circadian photoreceptor.* Journal of Neuroscience, 21(16), 6405–6412. [PubMed 11487664](https://pubmed.ncbi.nlm.nih.gov/11487664/)
8. Yoshimoto, S., Garcia, J., Jiang, F., Wilkins, A. J., Takeuchi, T., & Webster, M. A. (2017). *Visual discomfort and flicker.* Vision Research, 136, 9–17. [DOI 10.1016/j.visres.2017.05.015](https://doi.org/10.1016/j.visres.2017.05.015)
9. *Grayscale smartphone intervention and daily screen time.* Mobile Media & Communication (2024). [DOI 10.1177/20501579231212062](https://doi.org/10.1177/20501579231212062)
10. Grüning, D. J., Riedel, J., & Lorenz-Spreen, P. (2023). *Directing smartphone use through the self-nudge app one sec.* PNAS, 120(18). [PubMed 36795756](https://pubmed.ncbi.nlm.nih.gov/36795756/)
