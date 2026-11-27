#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

APP_NAME="MacTune"
BUILD_DIR="$ROOT/build"
APP="$BUILD_DIR/$APP_NAME.app"
ICON="$ROOT/Resources/AppIcon.icns"
SDK="$(xcrun --show-sdk-path)"
ARCH="${ARCH:-$(uname -m)}"
MIN_MACOS="12.0"
TARGET="$ARCH-apple-macos$MIN_MACOS"

echo "Building $APP_NAME for $ARCH (minimum macOS $MIN_MACOS)"

mkdir -p "$BUILD_DIR/obj" "$BUILD_DIR/bin" "$ROOT/Resources"

# 1. C telemetry layer
clang -O2 -Wall -isysroot "$SDK" -mmacosx-version-min="$MIN_MACOS" \
    -I "$ROOT/Sources/CTelemetry/include" \
    -c "$ROOT/Sources/CTelemetry/ctelemetry.c" \
    -o "$BUILD_DIR/obj/ctelemetry.o"

# 2. Privileged helper
swiftc -O -sdk "$SDK" -target "$TARGET" \
    -import-objc-header "$ROOT/Sources/CTelemetry/include/CTelemetry.h" \
    "$ROOT"/Sources/Shared/*.swift \
    "$ROOT"/Sources/MacTuneHelper/*.swift \
    "$BUILD_DIR/obj/ctelemetry.o" \
    -o "$BUILD_DIR/bin/mactune-helper"

# 3. SwiftUI app
APP_SOURCES=$(find "$ROOT/Sources/MacTune" -name '*.swift' | sort)
swiftc -parse-as-library -O -sdk "$SDK" -target "$TARGET" \
    -import-objc-header "$ROOT/Sources/CTelemetry/include/CTelemetry.h" \
    "$ROOT"/Sources/Shared/*.swift \
    $APP_SOURCES \
    "$BUILD_DIR/obj/ctelemetry.o" \
    -framework SwiftUI -framework AppKit \
    -o "$BUILD_DIR/bin/$APP_NAME"

# 4. Icon
if [ ! -f "$ICON" ] || [ "$ROOT/scripts/make-icon.swift" -nt "$ICON" ]; then
    echo "Drawing app icon"
    rm -rf "$BUILD_DIR/AppIcon.iconset"
    swift "$ROOT/scripts/make-icon.swift" "$BUILD_DIR/AppIcon.iconset"
    iconutil -c icns "$BUILD_DIR/AppIcon.iconset" -o "$ICON"
fi

# 5. Bundle
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ICON" "$APP/Contents/Resources/AppIcon.icns"
cp "$ROOT/LICENSE" "$APP/Contents/Resources/LICENSE"
cp "$BUILD_DIR/bin/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
cp "$BUILD_DIR/bin/mactune-helper" "$APP/Contents/MacOS/mactune-helper"
printf 'APPL????' > "$APP/Contents/PkgInfo"
chmod +x "$APP/Contents/MacOS/$APP_NAME" "$APP/Contents/MacOS/mactune-helper"

# 6. Ad-hoc signature. A Developer ID signature can replace this for distribution.
codesign --force --sign - "$APP/Contents/MacOS/mactune-helper"
codesign --force --sign - "$APP"

echo "Built $APP"
echo "Run it with: open \"$APP\""
