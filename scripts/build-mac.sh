#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
MAC_PKG="$ROOT_DIR/FlatpageMac"
DIST_DIR="$ROOT_DIR/dist"
APP_NAME="Flatpage.app"
APP_BUNDLE="$DIST_DIR/$APP_NAME"
INSTALL_PATH="/Applications/$APP_NAME"

echo "==> Running FlatpageCore unit tests..."
(cd "$ROOT_DIR/Packages/FlatpageCore" && swift test)

echo "==> Building FlatpageMac (Release, arm64)..."
(cd "$MAC_PKG" && swift build -c release)
BIN_PATH="$MAC_PKG/.build/release/FlatpageMac"

if [[ ! -f "$BIN_PATH" ]]; then
  echo "ERROR: Release binary not found at $BIN_PATH"
  exit 1
fi

echo "==> Packaging $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/FlatpageMac"
chmod +x "$APP_BUNDLE/Contents/MacOS/FlatpageMac"

# Generate a crisp monochrome paper-fold .icns icon using Python + iconutil
ICONSET_DIR="$(mktemp -d)/Flatpage.iconset"
mkdir -p "$ICONSET_DIR"
python3 - <<PYEOF
import struct, zlib, pathlib

def write_png(path, size):
    # Minimalist archival cream page with subtle folded corner & ruled ink lines
    rows = []
    pad = int(size * 0.14)
    fold = int(size * 0.24)
    for y in range(size):
        row = bytearray([0])
        for x in range(size):
            in_page = (pad <= x < size - pad) and (pad <= y < size - pad)
            in_corner = (x >= size - pad - fold) and (y < pad + fold) and ((x - (size - pad - fold)) + (y - pad) > fold)
            if not in_page or in_corner:
                row.extend((0, 0, 0, 0))
                continue
            # Border
            on_border = (x == pad or x == size - pad - 1 or y == pad or y == size - pad - 1)
            on_fold = (x >= size - pad - fold) and (y < pad + fold)
            if on_border:
                row.extend((46, 44, 40, 255))
            elif on_fold:
                row.extend((222, 217, 205, 255))
            else:
                # Subtle ink text lines
                rel_y = (y - pad) / max(1, size - 2 * pad)
                rel_x = (x - pad) / max(1, size - 2 * pad)
                is_line = (0.28 < rel_y < 0.80) and (0.16 < rel_x < 0.82) and (int(rel_y * 16) % 2 == 0) and (abs((rel_y * 16) % 1 - 0.5) < 0.18)
                if is_line and not (rel_y < 0.36 and rel_x > 0.62):
                    row.extend((54, 52, 48, 220))
                else:
                    row.extend((244, 240, 230, 255))
        rows.append(bytes(row))
    raw = b"".join(rows)
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xffffffff)
    ihdr = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    pathlib.Path(path).write_bytes(png)

iconset = pathlib.Path("$ICONSET_DIR")
for s in [16, 32, 128, 256, 512]:
    write_png(iconset / f"icon_{s}x{s}.png", s)
    write_png(iconset / f"icon_{s}x{s}@2x.png", s * 2)
PYEOF
iconutil -c icns "$ICONSET_DIR" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns" || true
rm -rf "$(dirname "$ICONSET_DIR")"

cat > "$APP_BUNDLE/Contents/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>FlatpageMac</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.flatpage.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Flatpage</string>
    <key>CFBundleDisplayName</key>
    <string>Flatpage</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>Flatpage optionally reads the active browser tab URL to enforce your chosen blocked websites and Now Playing status.</string>
</dict>
</plist>
PLIST

echo "==> Ad-hoc signing $APP_BUNDLE..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "==> Installing to $INSTALL_PATH..."
rm -rf "$INSTALL_PATH"
cp -R "$APP_BUNDLE" "$INSTALL_PATH"

echo "==> Done! Built & installed: $INSTALL_PATH"
