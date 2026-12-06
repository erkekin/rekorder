#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

CONFIG="${1:-release}"
APP_NAME="Rekorder"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"

echo "==> Building $APP_NAME ($CONFIG)..."
swift build -c "$CONFIG"

BIN_PATH="$(swift build -c "$CONFIG" --show-bin-path)/$APP_NAME"
if [[ ! -f "$BIN_PATH" ]]; then
    echo "Error: Built binary not found at $BIN_PATH" >&2
    exit 1
fi

echo "==> Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$ROOT_DIR/Info.plist" "$APP_BUNDLE/Contents/Info.plist"

CLI_PATH="$(dirname "$BIN_PATH")/rekorder-cli"
if [[ ! -f "$CLI_PATH" ]]; then
    echo "Error: Built command-line tool not found at $CLI_PATH" >&2
    exit 1
fi
mkdir -p "$APP_BUNDLE/Contents/Helpers"
cp "$CLI_PATH" "$APP_BUNDLE/Contents/Helpers/rekorder"

WIDGET_BIN_PATH="$(dirname "$BIN_PATH")/RekorderWidget"
if [[ ! -f "$WIDGET_BIN_PATH" ]]; then
    echo "Error: Built widget binary not found at $WIDGET_BIN_PATH" >&2
    exit 1
fi
WIDGET_BUNDLE="$APP_BUNDLE/Contents/PlugIns/RekorderWidget.appex"
mkdir -p "$WIDGET_BUNDLE/Contents/MacOS" "$WIDGET_BUNDLE/Contents/Resources"
cp "$WIDGET_BIN_PATH" "$WIDGET_BUNDLE/Contents/MacOS/RekorderWidget"
cp "$ROOT_DIR/WidgetInfo.plist" "$WIDGET_BUNDLE/Contents/Info.plist"

# Generate AppIntents metadata (for Spotlight Actions & Shortcuts) if Xcode's processor is available
if METADATA_TOOL="$(xcrun --find appintentsmetadataprocessor 2>/dev/null)" && [[ -x "$METADATA_TOOL" ]]; then
    CONFIG_CAP="$(tr '[:lower:]' '[:upper:]' <<< "${CONFIG:0:1}")${CONFIG:1}"
    ARCH="$(uname -m)"
    TOOLCHAIN_DIR="$(dirname "$(dirname "$(dirname "$METADATA_TOOL")")")"
    SDK_ROOT="$(xcrun --sdk macosx --show-sdk-path 2>/dev/null || echo "/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk")"
    XCODE_VER="$(xcodebuild -version 2>/dev/null | awk '/Build version/ {print $3}' || echo "1600")"

    generate_appintents_metadata() {
        local module_name="$1"
        local source_dir="$2"
        local build_subdir="$3"
        local output_bundle="$4"
        local const_dir="$ROOT_DIR/.build/out/Intermediates.noindex/Rekorder.build/$CONFIG_CAP/$build_subdir/Objects-normal/$ARCH"
        if [[ ! -d "$const_dir" ]]; then
            return 0
        fi
        local tmp_dir
        tmp_dir="$(mktemp -d)"
        find "$source_dir" -name '*.swift' > "$tmp_dir/sources.txt"
        find "$const_dir" -name '*.swiftconstvalues' > "$tmp_dir/constvals.txt"
        if [[ -s "$tmp_dir/constvals.txt" ]]; then
            echo "==> Extracting AppIntents metadata for $module_name..."
            "$METADATA_TOOL" \
                --output "$output_bundle" \
                --toolchain-dir "$TOOLCHAIN_DIR" \
                --module-name "$module_name" \
                --sdk-root "$SDK_ROOT" \
                --xcode-version "$XCODE_VER" \
                --platform-family macOS \
                --deployment-target 15.0 \
                --target-triple "${ARCH}-apple-macos15.0" \
                --source-file-list "$tmp_dir/sources.txt" \
                --swift-const-vals-list "$tmp_dir/constvals.txt" \
                --no-app-shortcuts-localization \
                --force
        fi
        rm -rf "$tmp_dir"
    }

    generate_appintents_metadata "Rekorder" "$ROOT_DIR/Sources/Rekorder" "Rekorder-p.build" "$APP_BUNDLE/Contents/Resources"
    generate_appintents_metadata "RekorderWidget" "$ROOT_DIR/Sources/RekorderWidget" "RekorderWidget-p.build" "$WIDGET_BUNDLE/Contents/Resources"
fi

# Generate AppIcon.icns if iconutil is available
if command -v iconutil >/dev/null 2>&1; then
    echo "==> Generating AppIcon.icns..."
    ICONSET_DIR="$BUILD_DIR/AppIcon.iconset"
    rm -rf "$ICONSET_DIR"
    mkdir -p "$ICONSET_DIR"

    swift - "$ICONSET_DIR" <<'EOF'
import AppKit
import Foundation

let iconsetPath = CommandLine.arguments[1]
let sizes: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png")
]

for (px, filename) in sizes {
    let size = NSSize(width: px, height: px)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let rect = NSRect(origin: .zero, size: size)
    let inset = CGFloat(px) * 0.08
    let bgRect = rect.insetBy(dx: inset, dy: inset)
    let cornerRadius = bgRect.width * 0.225

    // Background rounded squircle with deep charcoal gradient
    let bgPath = NSBezierPath(roundedRect: bgRect, xRadius: cornerRadius, yRadius: cornerRadius)
    let gradient = NSGradient(
        starting: NSColor(calibratedRed: 0.16, green: 0.17, blue: 0.20, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.11, alpha: 1.0)
    )!
    gradient.draw(in: bgPath, angle: -90)

    // Subtle rim highlight
    NSColor.white.withAlphaComponent(0.14).setStroke()
    bgPath.lineWidth = max(1.0, CGFloat(px) * 0.012)
    bgPath.stroke()

    // Outer translucent red glow ring
    let center = NSPoint(x: rect.midX, y: rect.midY)
    let outerRadius = bgRect.width * 0.30
    let outerCircle = NSBezierPath(
        ovalIn: NSRect(
            x: center.x - outerRadius,
            y: center.y - outerRadius,
            width: outerRadius * 2,
            height: outerRadius * 2
        )
    )
    NSColor(calibratedRed: 0.96, green: 0.24, blue: 0.26, alpha: 0.25).setFill()
    outerCircle.fill()

    // Inner bright red record button circle
    let innerRadius = bgRect.width * 0.20
    let innerCircle = NSBezierPath(
        ovalIn: NSRect(
            x: center.x - innerRadius,
            y: center.y - innerRadius,
            width: innerRadius * 2,
            height: innerRadius * 2
        )
    )
    let redGradient = NSGradient(
        starting: NSColor(calibratedRed: 1.0, green: 0.32, blue: 0.30, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.85, green: 0.14, blue: 0.18, alpha: 1.0)
    )!
    redGradient.draw(in: innerCircle, angle: -90)

    NSGraphicsContext.restoreGraphicsState()

    if let pngData = rep.representation(using: .png, properties: [:]) {
        let outURL = URL(fileURLWithPath: iconsetPath).appendingPathComponent(filename)
        try? pngData.write(to: outURL)
    }
}
EOF

    iconutil -c icns "$ICONSET_DIR" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
    rm -rf "$ICONSET_DIR"
fi

SIGN_IDENTITY="${SIGN_IDENTITY:--}"
echo "==> Code signing $APP_BUNDLE (identity: $SIGN_IDENTITY)..."
codesign --force --sign "$SIGN_IDENTITY" "$APP_BUNDLE/Contents/Helpers/rekorder"
codesign --force --sign "$SIGN_IDENTITY" --entitlements "$ROOT_DIR/RekorderWidget.entitlements" "$WIDGET_BUNDLE"
codesign --force --sign "$SIGN_IDENTITY" --entitlements "$ROOT_DIR/Rekorder.entitlements" "$APP_BUNDLE"

echo "==> Done! App bundle created at:"
echo "    $APP_BUNDLE"
echo "    Command-line tool: $APP_BUNDLE/Contents/Helpers/rekorder"
echo "    Desktop widget:    $WIDGET_BUNDLE"
