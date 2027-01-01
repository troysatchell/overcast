# Overcast

Free, 100% local, zero-telemetry macOS + iPhone paper display suite combining **Kindle-grade E-Ink optics**, **independent per-display multi-monitor calibration** (Brightness, White Cap, Black Floor, Saturation, Warmth, Texture, and Desk Lamp per screen), **10 procedural Metal paper & fabric textures**, **Desk Lamp lighting**, **Art Mode framed idle gallery**, **Flicker-Free software dimming & temporal dithering disable**, **Focus & Keychain-locked Limits**, and a switchable **Overcast Home** desktop shell with built-in **Books (EPUB/PDF/MD)**, **Markdown Writer**, **Ink Notebook**, and **Calm Browser**.

## Build & Install (macOS)

```bash
./scripts/build-mac.sh
open /Applications/Overcast.app
```

## Global Shortcuts

| Shortcut | Action |
| :--- | :--- |
| `⌘⇧P` | Toggle Overcast paper display on / off |
| `⌃⌥⌘⎋` | Quick True-Color Peek (instant bypass & return) |
| `⌘⇧H` | Switch between **Overcast Home** shell and **Desktop Lite** mode |
| `⌘⇧A` | Launch **Art Mode** framed painting gallery |
| `⌃⌥⌘[` / `⌃⌥⌘]` | Flicker-Free Software Brightness Down / Up |
| `⌃↑` / `⌃↓` / `⌃←→` | Overcast Home: Recents cards / Go Home / Cycle open apps |
| `⌥Click` / `⌘Space` | Overcast Home: Split Screen (20%–80%) / Universal Search |

## iPhone Companion & Safari Web Extension

Open [OvercastiOS.xcodeproj](file:///Users/troy/repos/flatpage/FlatpageiOS/OvercastiOS.xcodeproj) in Xcode to build `Overcast` (Native Reader, Markdown Writer, Ink Notebook, shared Metal paper shaders, sub-minimum dimmer, and 30-second Shortcuts System-Mode guide) plus the bundled `OvercastSafariExtension`.

## Local User Files

All user content lives as real, open files in `~/Documents/Overcast/`:
- `Notes/*.md` — plain Markdown notes editable in any app
- `Books/` & `Articles/` — imported EPUB, PDF, Markdown, TXT & saved Reading Mode articles
- `Notebooks/` — vector Ink Notebooks
- `Gallery/` — optional personal paintings/photos for Art Mode
