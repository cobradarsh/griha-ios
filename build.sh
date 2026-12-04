#!/bin/bash
# Builds Griha.ipa (SwiftUI, ad-hoc signed with TrollStore entitlements). Needs Xcode; no project file.
set -euo pipefail
cd "$(dirname "$0")"

OUT=build
APP="$OUT/Payload/Griha.app"
MIN_IOS=16.0
rm -rf "$OUT"
mkdir -p "$APP"

SDK="$(xcrun --sdk iphoneos --show-sdk-path)"

echo "== app executable (swiftc)"
xcrun --sdk iphoneos swiftc \
    -target arm64-apple-ios"$MIN_IOS" \
    -sdk "$SDK" \
    -parse-as-library -O \
    -framework SwiftUI -framework UIKit -framework Foundation -framework Combine \
    -framework Vision -framework VisionKit -framework CoreImage -framework PhotosUI \
    -framework Charts -framework LocalAuthentication -framework ImageIO \
    App/Core/*.swift App/Sources/*.swift \
    -o "$APP/Griha"

echo "== asset catalog (icon)"
xcrun actool App/Assets.xcassets --compile "$APP" --platform iphoneos \
    --minimum-deployment-target "$MIN_IOS" --target-device iphone \
    --app-icon AppIcon --output-partial-info-plist "$OUT/assets-info.plist" \
    --errors --warnings --notices --output-format human-readable-text

echo "== Info.plist"
cp App/Info.plist "$APP/Info.plist"
/usr/libexec/PlistBuddy -c "Merge $OUT/assets-info.plist" "$APP/Info.plist"
plutil -lint "$APP/Info.plist"
plutil -convert binary1 "$APP/Info.plist"
printf 'APPL????' > "$APP/PkgInfo"

echo "== symbol list (checked by the self-test on the device)"
bash tools/symbols.sh > "$APP/symbols.txt"
wc -l "$APP/symbols.txt"

echo "== sign (ad-hoc + TrollStore entitlements)"
codesign --force --sign - --timestamp=none --generate-entitlement-der \
    --entitlements App/app.entitlements "$APP"

echo "== package"
(cd "$OUT" && zip -qry Griha.ipa Payload)
ls -la "$OUT"
