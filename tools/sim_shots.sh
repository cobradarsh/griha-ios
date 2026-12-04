#!/bin/bash
# Builds Griha for the iOS Simulator, runs the self-test and screenshots each screen with made-up demo data
# (GRIHA_DEMO=1 keeps it in Documents/Demo). Needs Xcode. Output: shots/*.png, shots/griha-selftest.log.
set -euo pipefail
cd "$(dirname "$0")/.."

OUT=build-sim
APP="$OUT/Griha.app"
MIN=16.0
BID=com.cobradarsh.griha
rm -rf "$OUT" shots
mkdir -p "$APP" shots
SDK="$(xcrun --sdk iphonesimulator --show-sdk-path)"
ARCH="$(uname -m)"

echo "== compile (simulator, $ARCH)"
xcrun --sdk iphonesimulator swiftc \
    -target "${ARCH}-apple-ios${MIN}-simulator" -sdk "$SDK" \
    -parse-as-library -O \
    -framework SwiftUI -framework UIKit -framework Foundation -framework Combine \
    -framework Vision -framework VisionKit -framework CoreImage -framework PhotosUI \
    -framework Charts -framework LocalAuthentication -framework ImageIO \
    App/Core/*.swift App/Sources/*.swift -o "$APP/Griha"

echo "== assets + plist"
xcrun actool App/Assets.xcassets --compile "$APP" --platform iphonesimulator \
    --minimum-deployment-target "$MIN" --target-device iphone \
    --app-icon AppIcon --output-partial-info-plist "$OUT/assets.plist" \
    --output-format human-readable-text
cp App/Info.plist "$APP/Info.plist"
/usr/libexec/PlistBuddy -c "Merge $OUT/assets.plist" "$APP/Info.plist"
bash tools/symbols.sh > "$APP/symbols.txt"
codesign --force --sign - --timestamp=none "$APP" >/dev/null 2>&1 || true

RUN=$(xcrun simctl list runtimes | grep -Eo 'com.apple.CoreSimulator.SimRuntime.iOS-[0-9-]+' | tail -1)
UDID=""
for DEV in "${SIM_DEVICE:-iPhone 14 Pro Max}" "iPhone 15 Pro Max" "iPhone 16 Pro Max" "iPhone 15 Pro"; do
    UDID=$(xcrun simctl create griha-sim "$DEV" "$RUN" 2>/dev/null) && { echo "== simulator $DEV on $RUN"; break; }
done
[ -n "$UDID" ] || { echo "no simulator device"; exit 1; }
trap 'xcrun simctl shutdown "$UDID" >/dev/null 2>&1 || true; xcrun simctl delete "$UDID" >/dev/null 2>&1 || true' EXIT
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b
xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100 >/dev/null 2>&1 || true
xcrun simctl install "$UDID" "$APP"

echo "== self-test (made-up bill photo: edges, flatten, read; statement PDF from demo data)"
env SIMCTL_CHILD_GRIHA_DEMO=1 SIMCTL_CHILD_GRIHA_SELFTEST=1 xcrun simctl launch --terminate-running-process "$UDID" $BID >/dev/null
CONT=$(xcrun simctl get_app_container "$UDID" $BID data)
for i in $(seq 1 30); do
    sleep 3
    if grep -q "SELFTEST DONE" "$CONT/Library/Caches/griha-selftest.log" 2>/dev/null; then break; fi
done
cp "$CONT/Library/Caches/griha-selftest.log" shots/ 2>/dev/null || echo "no self-test log"
cp "$CONT/Library/Caches/selftest-flat.jpg" shots/ 2>/dev/null || true
cp "$CONT/Library/Caches/statement-p1.png" shots/ 2>/dev/null || true
cp "$CONT/Library/Caches/statement-p2.png" shots/ 2>/dev/null || true
cat shots/griha-selftest.log 2>/dev/null || true

# Relaunch fresh onto each screen (atomic relaunch, so the environment is read again each time).
# A shot under 120 kB is the black launch screen; over 2.5 MB it is the colourful Home Screen (the app was still
# opening, or it crashed): both are taken again.
shoot () { # name wait KEY=VALUE...
    local name=$1 wait=$2; shift 2
    local vars=(SIMCTL_CHILD_GRIHA_DEMO=1)
    for kv in "$@"; do vars+=("SIMCTL_CHILD_$kv"); done
    env "${vars[@]}" xcrun simctl launch --terminate-running-process "$UDID" $BID >/dev/null
    for i in 1 2 3 4 5 6; do
        sleep "$wait"
        xcrun simctl io "$UDID" screenshot "shots/$name.png" >/dev/null 2>&1 || true
        sz=$(stat -f%z "shots/$name.png" 2>/dev/null || echo 0)
        echo "   $name try $i: ${sz} bytes"
        [ "$sz" -gt 120000 ] && [ "$sz" -lt 2500000 ] && break
        [ "$sz" -ge 2500000 ] && echo "   $name: Home Screen showing, the app is not up (still opening, or crashed)"
    done
}
shoot 01-building     5 GRIHA_TAB=building
shoot 02-floor-3rd    5 GRIHA_SHEET=floor:f3
shoot 03-floor-1st    5 GRIHA_SHEET=floor:f1
shoot 04-floor-yours  4 GRIHA_SHEET=floor:f2
shoot 05-water        4 GRIHA_SHEET=category:water
shoot 06-year         4 GRIHA_SHEET=year
shoot 07-bills        4 GRIHA_TAB=bills
shoot 08-bill         4 GRIHA_SHEET=bill
shoot 09-crop         7 GRIHA_SHEET=crop
shoot 10-editor      40 GRIHA_SHEET=editor     # OCR takes ~25 s in the simulator
shoot 11-notes        4 GRIHA_TAB=notes
shoot 12-note         4 GRIHA_SHEET=note
shoot 13-setup        4 GRIHA_TAB=setup
shoot 14-floor-setup  4 GRIHA_SHEET=flooreditor:f3
shoot 15-fixed        4 GRIHA_SHEET=fixed
shoot 16-building-end 5 GRIHA_TAB=building GRIHA_SCROLL=end
shoot 17-floor-1st-end 5 GRIHA_SHEET=floor:f1 GRIHA_SCROLL=end
shoot 18-first-run   5 GRIHA_DEMO=0 GRIHA_TAB=building      # an empty building, as on a new install
ls -la shots

echo "== crash reports"
found=0
for r in "$HOME"/Library/Logs/DiagnosticReports/Griha*; do
    [ -e "$r" ] || continue
    found=1
    echo "--- $r"
    head -c 6000 "$r"; echo
done
[ $found -eq 1 ] || echo "none"
