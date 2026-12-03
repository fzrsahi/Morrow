#!/usr/bin/env bash
set -euo pipefail

# Ensure Xcode.app toolchain is used even if xcode-select points at CLT.
if [ -d /Applications/Xcode.app/Contents/Developer ]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

# Usage: [BUILD_ARCH=universal|arm64] ./macos/scripts/build-dmg.sh <version>
# Example: ./macos/scripts/build-dmg.sh 1.0.7
# Example: BUILD_ARCH=arm64 SKIP_SIGN=1 SKIP_NOTARIZE=1 ./macos/scripts/build-dmg.sh 1.0.7

VERSION="${1:-}"
if [[ -z "$VERSION" ]]; then
    echo "Usage: $0 <version>" >&2
    exit 1
fi

# macos/, the Swift package root: Info.plist, the assets, appcast*.xml,
# Sources/ and .build/ all live here.
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$REPO_ROOT/.build"
RELEASE_DIR="$BUILD_DIR/release"
STAGING_DIR="$BUILD_DIR/dmg-staging"
APP_DIR="$STAGING_DIR/Morrow.app"
CONTENTS_DIR="$APP_DIR/Contents"
OUTPUT_DMG="$BUILD_DIR/Morrow.dmg"
BUILD_ARCH="${BUILD_ARCH:-universal}"

case "$BUILD_ARCH" in
    universal|arm64)
        ;;
    *)
        echo "ERROR: BUILD_ARCH must be 'universal' or 'arm64' (got '$BUILD_ARCH')" >&2
        exit 1
        ;;
esac

echo "==> Building Morrow ${VERSION} (${BUILD_ARCH})"

cd "$REPO_ROOT"
source "$REPO_ROOT/scripts/swiftpm-release.sh"
ARM_DIR=$(swiftpm_release_build arm64)
if [ "$BUILD_ARCH" = universal ]; then
    X86_DIR=$(swiftpm_release_build x86_64)
fi

echo "==> Assembling .app bundle"

# Clean and recreate staging
rm -rf "$STAGING_DIR"
mkdir -p "$CONTENTS_DIR/MacOS"
mkdir -p "$CONTENTS_DIR/Helpers"
mkdir -p "$CONTENTS_DIR/Resources"

case "$BUILD_ARCH" in
    universal)
        # Create universal binaries
        lipo -create "$ARM_DIR/Morrow" "$X86_DIR/Morrow" \
             -output "$CONTENTS_DIR/MacOS/Morrow" 2>/dev/null || \
        lipo -create "$ARM_DIR/CodeIsland" "$X86_DIR/CodeIsland" \
             -output "$CONTENTS_DIR/MacOS/Morrow"
        lipo -create "$ARM_DIR/morrow-bridge" "$X86_DIR/morrow-bridge" \
             -output "$CONTENTS_DIR/Helpers/morrow-bridge" 2>/dev/null || \
        lipo -create "$ARM_DIR/codeisland-bridge" "$X86_DIR/codeisland-bridge" \
             -output "$CONTENTS_DIR/Helpers/morrow-bridge"
        ln -sf "morrow-bridge" "$CONTENTS_DIR/Helpers/codeisland-bridge"
        ;;
    arm64)
        if [ -f "$ARM_DIR/Morrow" ]; then
            cp "$ARM_DIR/Morrow" "$CONTENTS_DIR/MacOS/Morrow"
        else
            cp "$ARM_DIR/CodeIsland" "$CONTENTS_DIR/MacOS/Morrow"
        fi
        if [ -f "$ARM_DIR/morrow-bridge" ]; then
            cp "$ARM_DIR/morrow-bridge" "$CONTENTS_DIR/Helpers/morrow-bridge"
            ln -sf "morrow-bridge" "$CONTENTS_DIR/Helpers/codeisland-bridge"
        else
            cp "$ARM_DIR/codeisland-bridge" "$CONTENTS_DIR/Helpers/codeisland-bridge"
            ln -sf "codeisland-bridge" "$CONTENTS_DIR/Helpers/morrow-bridge"
        fi
        ;;
esac
chmod +x "$CONTENTS_DIR/MacOS/Morrow" "$CONTENTS_DIR/Helpers/"*

# Write Info.plist (use macos/Info.plist as base, update version)
CURRENT_VER=$(defaults read "$REPO_ROOT/Info.plist" CFBundleShortVersionString)
sed -e "s/<string>${CURRENT_VER}<\/string>/<string>${VERSION}<\/string>/g" \
    "$REPO_ROOT/Info.plist" > "$CONTENTS_DIR/Info.plist"

# Direct beta builds to the isolated beta feed URL
if [[ "$VERSION" =~ (-dev|-beta) ]]; then
    sed -i '' 's|https://codeisland.azhr.cloud/appcast.xml|https://codeisland.azhr.cloud/appcast-dev.xml|g' "$CONTENTS_DIR/Info.plist" 2>/dev/null || \
    sed -i 's|https://codeisland.azhr.cloud/appcast.xml|https://codeisland.azhr.cloud/appcast-dev.xml|g' "$CONTENTS_DIR/Info.plist"
    echo "==> Configured Sparkle Beta feed: appcast-dev.xml"
fi

# Generate DMG background (1x/2x Retina) and Modern Tomo .icns assets
DMG_ASSETS_DIR="$BUILD_DIR/dmg-assets"
DMG_BG_TIFF="$DMG_ASSETS_DIR/background.tiff"
VOL_ICON_ICNS="$DMG_ASSETS_DIR/VolumeIcon.icns"
APP_ICON_FALLBACK_ICNS="$DMG_ASSETS_DIR/AppIconFallback.icns"
SWIFT_MODULE_CACHE="$BUILD_DIR/swift-module-cache"
rm -rf "$DMG_ASSETS_DIR"
mkdir -p "$DMG_ASSETS_DIR" "$SWIFT_MODULE_CACHE"
if [ -f "$REPO_ROOT/scripts/generate-dmg-assets.swift" ]; then
    echo "==> Generating DMG background & Modern Tomo volume icon"
    swift -module-cache-path "$SWIFT_MODULE_CACHE" \
        "$REPO_ROOT/scripts/generate-dmg-assets.swift" "$VERSION" "$DMG_ASSETS_DIR"
    if command -v sips >/dev/null 2>&1 && command -v tiffutil >/dev/null 2>&1; then
        sips -s dpiWidth 72 -s dpiHeight 72 "$DMG_ASSETS_DIR/dmg-background-1x.png" >/dev/null
        sips -s dpiWidth 144 -s dpiHeight 144 "$DMG_ASSETS_DIR/dmg-background-2x.png" >/dev/null
        tiffutil -cathidpicheck \
            "$DMG_ASSETS_DIR/dmg-background-1x.png" \
            "$DMG_ASSETS_DIR/dmg-background-2x.png" \
            -out "$DMG_BG_TIFF"
    fi
    if command -v iconutil >/dev/null 2>&1; then
        iconutil -c icns "$DMG_ASSETS_DIR/VolumeIcon.iconset" -o "$VOL_ICON_ICNS"
        iconutil -c icns "$DMG_ASSETS_DIR/AppIconFallback.iconset" -o "$APP_ICON_FALLBACK_ICNS"
    fi
fi

# Compile app icon and asset catalog (requires Xcode.app, fallback to Modern Tomo on CLT)
GENERATED_ICON="$BUILD_DIR/generated-icon/AppIcon.icon"
ICON_INPUT="$REPO_ROOT/AppIcon.icon"
if [ -f "$REPO_ROOT/scripts/generate-tomo-icon.swift" ]; then
    mkdir -p "$SWIFT_MODULE_CACHE"
    if swift -module-cache-path "$SWIFT_MODULE_CACHE" \
        "$REPO_ROOT/scripts/generate-tomo-icon.swift" "$GENERATED_ICON"; then
        ICON_INPUT="$GENERATED_ICON"
        echo "==> Generated Modern Tomo AppIcon.icon"
    fi
fi

if xcrun --find actool >/dev/null 2>&1; then
    xcrun actool \
        --output-format human-readable-text \
        --notices --warnings --errors \
        --platform macosx \
        --target-device mac \
        --minimum-deployment-target 14.0 \
        --app-icon AppIcon \
        --output-partial-info-plist /dev/null \
        --compile "$CONTENTS_DIR/Resources" \
        "$REPO_ROOT/Assets.xcassets" \
        "$ICON_INPUT"
else
    echo "==> xcrun actool not found (CLT environment). Using Modern Tomo fallback AppIcon.icns."
fi

# Finder still relies on CFBundleIconFile/AppIcon.icns for some copied or
# unsigned bundles. Prefer the freshly generated Modern Tomo fallback so DMG
# builds never regress to the legacy icon.
if [ ! -s "$CONTENTS_DIR/Resources/AppIcon.icns" ]; then
    if [ -s "$APP_ICON_FALLBACK_ICNS" ]; then
        cp "$APP_ICON_FALLBACK_ICNS" "$CONTENTS_DIR/Resources/AppIcon.icns"
        echo "==> Copied Modern Tomo fallback AppIcon.icns"
    elif [ -s "$REPO_ROOT/Sources/Morrow/Resources/AppIcon.icns" ]; then
        cp "$REPO_ROOT/Sources/Morrow/Resources/AppIcon.icns" \
            "$CONTENTS_DIR/Resources/AppIcon.icns"
        echo "==> Copied fallback AppIcon.icns"
    elif [ -s "$REPO_ROOT/Sources/CodeIsland/Resources/AppIcon.icns" ]; then
        cp "$REPO_ROOT/Sources/CodeIsland/Resources/AppIcon.icns" \
            "$CONTENTS_DIR/Resources/AppIcon.icns"
        echo "==> Copied fallback AppIcon.icns"
    else
        echo "ERROR: AppIcon.icns was not generated and no fallback icon exists" >&2
        exit 1
    fi
fi

# Copy the SPM resource bundle into Contents/Resources/
if [ -d "$ARM_DIR/Morrow_Morrow.bundle" ]; then
    cp -R "$ARM_DIR/Morrow_Morrow.bundle" "$CONTENTS_DIR/Resources/"
elif [ -d "$ARM_DIR/CodeIsland_CodeIsland.bundle" ]; then
    cp -R "$ARM_DIR/CodeIsland_CodeIsland.bundle" "$CONTENTS_DIR/Resources/"
fi

# ---------------------------------------------------------------------------
# Embed Sparkle.framework. The default release build keeps Sparkle universal;
# arm64 builds thin it while copying so the unsigned CI artifact stays ARM-only.
# The xcframework slice already contains signed Autoupdate / Updater.app / XPC
# services, so we keep those signatures intact and sign only the outer bundle
# below — never pass --deep/--force through the framework.
# ---------------------------------------------------------------------------
mkdir -p "$CONTENTS_DIR/Frameworks"
SPARKLE_SRC="$BUILD_DIR/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
if [ ! -d "$SPARKLE_SRC" ]; then
    echo "ERROR: $SPARKLE_SRC not found. Run 'swift build -c release' first to let SwiftPM resolve Sparkle." >&2
    exit 1
fi
rm -rf "$CONTENTS_DIR/Frameworks/Sparkle.framework"
case "$BUILD_ARCH" in
    universal)
        cp -R "$SPARKLE_SRC" "$CONTENTS_DIR/Frameworks/"
        ;;
    arm64)
        ditto --arch arm64 "$SPARKLE_SRC" "$CONTENTS_DIR/Frameworks/Sparkle.framework"
        ;;
esac
echo "==> Embedded Sparkle.framework from $SPARKLE_SRC"

# SwiftPM builds binaries with @loader_path as the only non-system rpath, which
# resolves Sparkle when the .dylib sits next to the executable (as it does
# inside .build/). Inside a real .app the binary lives in Contents/MacOS while
# the framework lives in Contents/Frameworks, so we add @executable_path/..
# /Frameworks explicitly. Changing the load commands invalidates any prior
# signature — we re-sign below.
install_name_tool -add_rpath "@executable_path/../Frameworks" \
    "$CONTENTS_DIR/MacOS/Morrow"
echo "==> Added @executable_path/../Frameworks rpath to Morrow binary"

echo "==> App bundle assembled at $APP_DIR"

# ---------------------------------------------------------------------------
# Developer ID signing. Skippable via SKIP_SIGN=1 for local dev builds.
# Override the identity with SIGN_IDENTITY=... if you have a different cert.
# ---------------------------------------------------------------------------
SIGN_IDENTITY="${SIGN_IDENTITY:-Developer ID Application: xuteng wang (K46MBL36P8)}"
APP_SIGNED=false

# Downloaded frameworks and local Finder operations can leave quarantine,
# provenance, or FinderInfo xattrs on nested executables. Codesign rejects those
# as "resource fork, Finder information, or similar detritus not allowed", so
# clear them before sealing the bundle.
find "$APP_DIR" -exec xattr -c {} + 2>/dev/null || true

adhoc_sign_app_for_local_permissions() {
    echo "==> Ad-hoc signing app with local entitlements"
    SPARKLE_FW="$CONTENTS_DIR/Frameworks/Sparkle.framework"
    SPARKLE_B="$SPARKLE_FW/Versions/B"

    for xpc in "$SPARKLE_B"/XPCServices/*.xpc; do
        [ -e "$xpc" ] || continue
        codesign --force --options runtime --sign - "$xpc"
    done
    [ -e "$SPARKLE_B/Autoupdate" ] && \
        codesign --force --options runtime --sign - "$SPARKLE_B/Autoupdate"
    [ -d "$SPARKLE_B/Updater.app" ] && \
        codesign --force --options runtime --sign - "$SPARKLE_B/Updater.app"
    codesign --force --options runtime --sign - "$SPARKLE_FW"

    for helper in "$CONTENTS_DIR"/Helpers/*; do
        [ -f "$helper" ] || continue
        codesign --force --options runtime --sign - "$helper"
    done

    codesign --force --options runtime \
        --entitlements "$REPO_ROOT/Morrow.entitlements" \
        --sign - \
        "$APP_DIR"
}

if [ "${SKIP_SIGN:-0}" = "1" ]; then
    echo "==> SKIP_SIGN=1 — skipping Developer ID signing"
    adhoc_sign_app_for_local_permissions
elif security find-identity -v -p codesigning | grep -q "$(printf '%s' "$SIGN_IDENTITY" | sed 's/[][\\.^$*/]/\\&/g')"; then
    echo "==> Signing with '$SIGN_IDENTITY' (inside-out for Sparkle, then outer bundle)"
    SPARKLE_FW="$CONTENTS_DIR/Frameworks/Sparkle.framework"
    SPARKLE_B="$SPARKLE_FW/Versions/B"

    # Inside-out: seal Sparkle's inner components with our identity first so
    # hardened runtime + notarization accept them. --force replaces the adhoc
    # signature SwiftPM left in place. No --deep at any step — we walk the
    # tree ourselves to keep ordering explicit.
    for xpc in "$SPARKLE_B"/XPCServices/*.xpc; do
        codesign --force --options runtime --timestamp \
            --sign "$SIGN_IDENTITY" "$xpc"
    done
    codesign --force --options runtime --timestamp \
        --sign "$SIGN_IDENTITY" "$SPARKLE_B/Autoupdate"
    codesign --force --options runtime --timestamp \
        --sign "$SIGN_IDENTITY" "$SPARKLE_B/Updater.app"
    codesign --force --options runtime --timestamp \
        --sign "$SIGN_IDENTITY" "$SPARKLE_FW"

    # Bundled helpers (hook bridge) also need a proper signature before the
    # outer bundle is sealed, otherwise codesign's nested check rejects the
    # parent with "code object is not signed at all / In subcomponent: ...".
    for helper in "$CONTENTS_DIR"/Helpers/*; do
        [ -f "$helper" ] || continue
        codesign --force --options runtime --timestamp \
            --sign "$SIGN_IDENTITY" "$helper"
    done

    # Finally, sign the main bundle. Entitlements only on the top-level app —
    # Sparkle components have their own entitlements baked into their signatures.
    codesign --force --options runtime --timestamp \
        --entitlements "$REPO_ROOT/Morrow.entitlements" \
        --sign "$SIGN_IDENTITY" \
        "$APP_DIR"

    echo "==> Verifying nested signatures"
    codesign --verify --deep --strict --verbose=2 "$APP_DIR"
    APP_SIGNED=true
else
    echo "==> Developer ID identity '$SIGN_IDENTITY' not in keychain — using ad-hoc signing"
    echo "    (install your Developer ID cert or set SIGN_IDENTITY=...)"
    adhoc_sign_app_for_local_permissions
fi

echo "==> Creating DMG"

# Remove previous DMG if exists
rm -f "$OUTPUT_DMG"

DMG_VOL_NAME="Morrow"
DMG_WIN_W=660
DMG_WIN_H=448
DMG_ICON_SIZE=112
DMG_APP_X=186
DMG_APP_Y=200
DMG_APPS_X=474
DMG_APPS_Y=200

if command -v create-dmg >/dev/null 2>&1; then
    CREATE_DMG_ARGS=(
        --volname "$DMG_VOL_NAME"
        --window-pos 200 120
        --window-size "$DMG_WIN_W" "$DMG_WIN_H"
        --icon-size "$DMG_ICON_SIZE"
        --icon "Morrow.app" "$DMG_APP_X" "$DMG_APP_Y"
        --hide-extension "Morrow.app"
        --app-drop-link "$DMG_APPS_X" "$DMG_APPS_Y"
        --no-internet-enable
        --sandbox-safe
    )
    [ -s "$VOL_ICON_ICNS" ] && CREATE_DMG_ARGS+=(--volicon "$VOL_ICON_ICNS")
    [ -s "$DMG_BG_TIFF" ] && CREATE_DMG_ARGS+=(--background "$DMG_BG_TIFF")
    create-dmg "${CREATE_DMG_ARGS[@]}" "$OUTPUT_DMG" "$STAGING_DIR/"
else
    echo "==> create-dmg not found — using native hdiutil + Finder styling"
    ln -sfn /Applications "$STAGING_DIR/Applications"
    if [ -s "$DMG_BG_TIFF" ]; then
        mkdir -p "$STAGING_DIR/.background"
        cp "$DMG_BG_TIFF" "$STAGING_DIR/.background/background.tiff"
    fi
    # Pre-seed .VolumeIcon.icns in staging so hdiutil create reserves HFS+ blocks for it.
    if [ -s "$VOL_ICON_ICNS" ]; then
        cp "$VOL_ICON_ICNS" "$STAGING_DIR/.VolumeIcon.icns"
    fi

    RW_DMG="$BUILD_DIR/Morrow-rw.dmg"
    RW_VOL_NAME="Morrow-Build-$$"
    rm -f "$RW_DMG"
    hdiutil create \
        -volname "$RW_VOL_NAME" \
        -srcfolder "$STAGING_DIR" \
        -fs HFS+ \
        -format UDRW \
        -ov \
        "$RW_DMG"

    DMG_DEVICE=""
    MOUNT_DIR=""
    cleanup_dmg_mount() {
        if [ -n "${MOUNT_DIR:-}" ] && [ -d "$MOUNT_DIR" ]; then
            hdiutil detach "$MOUNT_DIR" -quiet 2>/dev/null || \
                hdiutil detach "$MOUNT_DIR" -force -quiet 2>/dev/null || true
        elif [ -n "${DMG_DEVICE:-}" ]; then
            hdiutil detach "$DMG_DEVICE" -quiet 2>/dev/null || \
                hdiutil detach "$DMG_DEVICE" -force -quiet 2>/dev/null || true
        fi
        rm -f "$RW_DMG"
    }
    trap cleanup_dmg_mount EXIT

    ATTACH_OUT=$(hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG")
    ATTACH_INFO=$(printf '%s\n' "$ATTACH_OUT" | \
        awk -F'\t' '/\/Volumes\// { gsub(/[[:space:]]+$/, "", $1); print $1 "|" $3; exit }')
    DMG_DEVICE="${ATTACH_INFO%%|*}"
    MOUNT_DIR="${ATTACH_INFO#*|}"

    if [ -z "$DMG_DEVICE" ] || [ -z "$MOUNT_DIR" ] || [ ! -d "$MOUNT_DIR" ]; then
        echo "ERROR: Failed to attach read-write DMG '$RW_DMG' (device='$DMG_DEVICE', mount='$MOUNT_DIR')" >&2
        exit 1
    fi

    SETFILE_BIN="$(command -v SetFile || xcrun --find SetFile 2>/dev/null || true)"
    if [ -n "$SETFILE_BIN" ] && [ -d "$MOUNT_DIR/.background" ]; then
        "$SETFILE_BIN" -a V "$MOUNT_DIR/.background" || true
    fi

    if [ "${SKIP_DMG_FINDER_STYLE:-0}" != "1" ] && command -v osascript >/dev/null 2>&1; then
        BG_CLAUSE=""
        if [ -f "$MOUNT_DIR/.background/background.tiff" ]; then
            BG_CLAUSE='set background picture of viewOptions to file ".background:background.tiff"'
        fi
        if osascript <<EOF
tell application "Finder"
    tell disk "$RW_VOL_NAME"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set pathbar visible of container window to false
        set the bounds of container window to {200, 120, $((200 + DMG_WIN_W)), $((120 + DMG_WIN_H))}
        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to $DMG_ICON_SIZE
        set text size of viewOptions to 13
        $BG_CLAUSE
        set position of item "Morrow.app" of container window to {$DMG_APP_X, $DMG_APP_Y}
        set position of item "Applications" of container window to {$DMG_APPS_X, $DMG_APPS_Y}
        try
            set extension hidden of item "Morrow.app" to true
        end try
        close
        open
        update without registering applications
        delay 2
        close
    end tell
end tell
EOF
        then
            echo "==> Styled Finder DMG layout (${DMG_WIN_W}x${DMG_WIN_H})"
        else
            echo "==> WARNING: Finder AppleScript styling skipped (headless or permission denied)"
        fi
    fi

    # Finder's `update` pass can strip .VolumeIcon.icns from the volume root,
    # so restore it and set the custom-icon / invisible flags after closing Finder,
    # then rename the volume from the temporary build name to "Morrow".
    if [ -s "$VOL_ICON_ICNS" ]; then
        cp "$VOL_ICON_ICNS" "$MOUNT_DIR/.VolumeIcon.icns"
        if [ -n "$SETFILE_BIN" ]; then
            "$SETFILE_BIN" -a C "$MOUNT_DIR" || true
            "$SETFILE_BIN" -a V "$MOUNT_DIR/.VolumeIcon.icns" || true
        fi
    fi

    diskutil rename "$DMG_DEVICE" "$DMG_VOL_NAME" >/dev/null
    MOUNT_DIR=""

    sync
    sleep 1
    hdiutil detach "$DMG_DEVICE" -quiet || { sleep 2; hdiutil detach "$DMG_DEVICE" -force; }
    DMG_DEVICE=""

    hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -ov -o "$OUTPUT_DMG"
    rm -f "$RW_DMG"
    trap - EXIT
fi

# Codesign the DMG container itself. Without this `spctl --assess` reports
# "no usable signature" on the dmg even when the inner .app is properly
# signed and the dmg is notarized + stapled — Sparkle's update flow can
# fail with "An error occurred while running the updater" in that state.
# Stapler still works without this step, but Sparkle's helper handoff is
# happier when the container is signed.
if [ "$APP_SIGNED" = true ]; then
    echo "==> Code-signing the DMG container"
    codesign --force --sign "$SIGN_IDENTITY" --timestamp "$OUTPUT_DMG"
fi

# ---------------------------------------------------------------------------
# Notarize + staple. Uses the "Morrow" keychain profile by default
# (xcrun notarytool store-credentials Morrow ...). Skippable via
# SKIP_NOTARIZE=1 for local dev builds. Override with NOTARY_PROFILE=....
# ---------------------------------------------------------------------------
NOTARY_PROFILE="${NOTARY_PROFILE:-Morrow}"
if [ "${SKIP_NOTARIZE:-0}" = "1" ]; then
    echo "==> SKIP_NOTARIZE=1 — release DMG is not notarized"
elif [ "$APP_SIGNED" != true ]; then
    echo "==> Skipping notarization (app was not Developer-ID signed)"
else
    echo "==> Submitting to Apple notary service (profile '$NOTARY_PROFILE')"
    if xcrun notarytool submit "$OUTPUT_DMG" \
        --keychain-profile "$NOTARY_PROFILE" \
        --wait; then
        xcrun stapler staple "$OUTPUT_DMG"
    else
        echo "==> Notarization failed — inspect the log above and, if missing, run:"
        echo "    xcrun notarytool store-credentials $NOTARY_PROFILE --apple-id <id> --team-id <team> --password <app-specific>"
        exit 1
    fi
fi

echo "==> Done: $OUTPUT_DMG"

if [ "${SKIP_SIGN:-0}" != "1" ] && [ "${SKIP_NOTARIZE:-0}" != "1" ]; then
    echo ""
    echo "==> Release checklist:"
    echo "    1. gh release create v${VERSION} --notes '…' \"$OUTPUT_DMG\""
    echo "    2. ./macos/scripts/update-appcast.sh ${VERSION} \"$OUTPUT_DMG\""
    echo "    3. git add macos/appcast.xml && git commit -m 'release: v${VERSION}' && git push"
fi
