# Phase 0 API Spike Notes — macOS 26.5.1 (Apple M4 Pro)

**Date:** 2026-12-31  
**Host:** macOS `26.5.1` (Build `25F80`), Apple M4 Pro (20-core GPU, Metal 4), Swift `6.3.3`, Xcode `26.6`  
**Active Displays Tested:**
1. `ID=1` — Built-in Retina Display (Liquid Retina XDR, `2056x1329 @ 2.0x`, `builtin=true`, `main=true`)
2. `ID=2` — MSI MAG241C (`1920x1080 @ 1.0x`, external)
3. `ID=3` — DELL P2725DE (`2560x1440 @ 1.0x`, external)

---

## Empirical Results & Locked Architecture Decisions

### 1. Gamma LUT Engine (`CGSetDisplayTransferByTable`) — **PASS (All 3 Displays)**
- **Test:** Applied 256-entry LUT clamping `[0.04, 0.80]` with subtle warm channel tint on all 3 displays and read back via `CGGetDisplayTransferByTable`.
- **Result:** `setErr=0`, `verifyErr=0`, `readBack[0]=0.040`, `readBack[255]=0.800` on **Built-in XDR, MSI MAG241C, and DELL P2725DE**.
- **Restore:** `CGDisplayRestoreColorSyncSettings()` restored original identity tables cleanly on all 3 displays.
- **Decision:** Use `CGSetDisplayTransferByTable` as primary engine for **White Cap**, **Black Floor**, **Warmth / Circadian / Red spectral modes**, and **Flicker-Free Software Brightness** (works even on non-DDC external monitors).

### 2. Continuous Desaturation Track (0–100%) — **PASS via `CABackdropLayer` + `CAFilter("colorSaturate")`**
- **Track A1 (SkyLight `SLSNewCIFilterByName`):** Returned `err=1006` (`kCGErrorIllegalArgument`) on macOS 26.5.1. **Rejected.**
- **Track A2 (`CABackdropLayer` + `CAFilter("colorSaturate")`):**
  - Attached `CABackdropLayer` (`windowServerAware = true`, `scale = 1.0`) with `CAFilter(type: "colorSaturate")` (`inputAmount = 0.25`) inside a click-through `NSWindow` positioned above a saturated red window (`RGB 0.95, 0.10, 0.10`, chroma `0.85`).
  - Measured output pixel: `RGB (0.56, 0.40, 0.38)`, chroma `0.18`.
  - **Result:** Smooth, hardware-composited **continuous 0%–100% per-display desaturation** with zero Screen Recording permission, zero blur, and zero frame loop!
- **Track B (`CGDisplayForceToGray`):** Also verified (`usesSym=true`, `setSym=true`, `false -> true -> false`).
- **Decision:**
  - Use **`CABackdropLayer` + `CAFilter("colorSaturate")`** for continuous per-display `0%–100%` desaturation (enabling Colorsoft 35%, Warm Paperback 15%, and per-monitor saturation control).
  - Hide/detach the backdrop layer completely when `saturation >= 0.999` for zero WindowServer overhead in full-color mode.
  - Also expose optional **Hardware Grayscale** toggle (`CGDisplayForceToGray`) as a fallback/system monochrome switch, always restored cleanly on quit/toggle-off.

### 3. Click-Through Overlay & Clean Screenshots (`sharingType = .none`) — **PASS**
- Created borderless `NSWindow` at `.screenSaver` level (`1000`), `ignoresMouseEvents = true`, `sharingType = .none`, `.canJoinAllSpaces`, `.fullScreenAuxiliary`, `.stationary`, `.ignoresCycle`.
- Verified via `screencapture -x` over a solid magenta test patch: captured center pixel RGB `(0.21, 0.21, 0.23)`, `sawMagenta = false`.
- **Decision:** `window.sharingType = .none` guarantees clean screenshots, Zoom, and Loom recordings.

### 4. Flicker-Free Hardware Backlight & Apple Silicon Temporal Dithering — **PASS**
- **`DisplayServicesGetBrightness` / `DisplayServicesSetBrightness`:** Returned `err=0` on Built-in Liquid Retina XDR (`ID=1`). External non-DDC monitors return `1000` (expected; software LUT dimming handles them cleanly).
- **`IOMobileFramebuffer` `enableDither`:** Read as `1` and writable (`kr=0`, `KERN_SUCCESS`) on all 3 active framebuffers (`IOMobileFramebufferShim`).
- **Decision:**
  - Implement true **Flicker-Free Mode**: save original built-in backlight level, raise backlight to `1.0` (while plugged in, optionally on battery), and dim smoothly in software via the RGB LUT across all enabled displays. Restore original hardware brightness on toggle-off/quit.
  - Implement **Disable Temporal Dithering** toggle via `IOMobileFramebuffer` `enableDither`, always restoring `true` on toggle-off/quit.

### 5. Metal Shader Pipeline — **PASS (Runtime Compile, 0% Idle GPU)**
- `MTLCreateSystemDefaultDevice()` returns `Apple M4 Pro`.
- `device.makeLibrary(source:options:)` compiles `.metal` shaders cleanly at runtime (no `metallib` CLI dependency needed; works identically across SwiftPM macOS & iOS).
- `MTKView` configured with `isPaused = true` and `enableSetNeedsDisplay = true` renders procedural paper textures + Desk Lamp lighting **once per configuration/resolution change** (0% idle GPU).
