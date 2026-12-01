#!/bin/bash
# Build the Mouse Panel App release assets (V1.2.0 release, App V1.0).
#
# Usage: ./build-release.sh [version]
#   version defaults to 1.2.0 (the PROJECT release version; the asset
#   filenames follow the release version, not the app's own 1.0).
#
# Outputs (in ../release/):
#   mouse-panel-<ver>.apk         release APK (signed)
#   mouse-panel-<ver>-debug.apk   debug APK (unsigned, testing only)
#   mouse-panel-<ver>.aab         release App Bundle (signed, Play Store)
#   SHA256SUMS                    SHA256 checksums of the above
#
# Release APK/AAB need Android signing (see app/README.md). Without a
# keystore, only the debug APK can be built; the script skips release
# artifacts and says so instead of failing silently.
set -euo pipefail

VER="${1:-1.2.0}"
APP_DIR="$(cd "$(dirname "$0")" && pwd)"
OUT="$APP_DIR/../release"
mkdir -p "$OUT"

cd "$APP_DIR"
flutter pub get
flutter analyze

# Debug APK (no signing needed).
flutter build apk --debug
cp build/app/outputs/flutter-apk/app-debug.apk \
   "$OUT/mouse-panel-$VER-debug.apk"

# Release APK + AAB (need android/key.properties + keystore).
if [ -f android/key.properties ]; then
    flutter build apk --release
    cp build/app/outputs/flutter-apk/app-release.apk \
       "$OUT/mouse-panel-$VER.apk"
    flutter build appbundle --release
    cp build/app/outputs/bundle/release/app-release.aab \
       "$OUT/mouse-panel-$VER.aab"
else
    echo "NOTE: android/key.properties missing — release APK/AAB skipped." >&2
    echo "Create a signing key first (see app/README.md), then re-run." >&2
fi

# Checksums for whatever was built.
cd "$OUT"
: > SHA256SUMS
for f in mouse-panel-"$VER".apk mouse-panel-"$VER"-debug.apk mouse-panel-"$VER".aab; do
    if [ -f "$f" ]; then
        sha256sum "$f" >> SHA256SUMS
    fi
done
sha256sum -c SHA256SUMS
ls -lh "$OUT"
