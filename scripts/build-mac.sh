#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
MAC_PKG="$ROOT_DIR/FlatpageMac"
DIST_DIR="$ROOT_DIR/dist"
APP_NAME="Overcast.app"
APP_BUNDLE="$DIST_DIR/$APP_NAME"
INSTALL_PATH="/Applications/$APP_NAME"

echo "==> Running FlatpageCore unit tests..."
(cd "$ROOT_DIR/Packages/FlatpageCore" && swift test)

echo "==> Building Overcast (Release, arm64)..."
(cd "$MAC_PKG" && swift build -c release)
BIN_PATH="$MAC_PKG/.build/release/FlatpageMac"

if [[ ! -f "$BIN_PATH" ]]; then
  echo "ERROR: Release binary not found at $BIN_PATH"
  exit 1
fi

echo "==> Packaging $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/Overcast"
chmod +x "$APP_BUNDLE/Contents/MacOS/Overcast"

# Generate a calm minimalist matte-overcast .icns icon using Python + iconutil
ICONSET_DIR="$(mktemp -d)/Overcast.iconset"
mkdir -p "$ICONSET_DIR"
python3 - <<PYEOF
import math, struct, zlib, pathlib

def write_png(path, size):
    rows = []
    cx, cy = size * 0.5, size * 0.5
    radius = size * 0.44
    for y in range(size):
        row = bytearray([0])
        for x in range(size):
            # Rounded squircle mask
            dx = abs(x - cx) / radius
            dy = abs(y - cy) / radius
            d = (dx ** 4 + dy ** 4) ** 0.25
            if d > 1.0:
                row.extend((0, 0, 0, 0))
                continue
            # Soft overcast matte sky gradient + calm diffused sun disc behind mist
            ny = (y - (cy - radius)) / max(1.0, 2 * radius)
            base_r = int(238 - ny * 26)
            base_g = int(234 - ny * 24)
            base_b = int(224 - ny * 20)
            # Soft low sun disc
            sd = math.hypot(x - size * 0.5, y - size * 0.44) / (size * 0.19)
            if sd < 1.0:
                blend = (1.0 - sd * sd) * 0.35
                base_r = int(base_r * (1 - blend) + 252 * blend)
                base_g = int(base_g * (1 - blend) + 248 * blend)
                base_b = int(base_b * (1 - blend) + 236 * blend)
            # Subtle mist horizon cloud band
            wave = size * 0.56 + math.sin((x / max(1, size)) * math.pi * 2.0) * size * 0.025
            if y > wave:
                band = min(1.0, (y - wave) / (size * 0.16))
                base_r = int(base_r * (1 - 0.18 * band) + 62 * 0.18 * band)
                base_g = int(base_g * (1 - 0.18 * band) + 60 * 0.18 * band)
                base_b = int(base_b * (1 - 0.18 * band) + 56 * 0.18 * band)
            # Crisp thin hairline border
            if d > 0.96:
                row.extend((58, 56, 52, 230))
            else:
                row.extend((base_r, base_g, base_b, 255))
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
    <string>Overcast</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.overcast.paper</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Overcast</string>
    <key>CFBundleDisplayName</key>
    <string>Overcast</string>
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
    <string>Overcast optionally reads the active browser tab URL to enforce your chosen blocked websites and Now Playing status.</string>
</dict>
</plist>
PLIST

echo "==> Ad-hoc signing $APP_BUNDLE..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "==> Installing to $INSTALL_PATH..."
rm -rf "$INSTALL_PATH"
cp -R "$APP_BUNDLE" "$INSTALL_PATH"

echo "==> Done! Built & installed: $INSTALL_PATH"
