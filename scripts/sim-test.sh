#!/bin/bash
# Runs the UI tests on a fresh iOS simulator.
# CI only (macOS). Usage: scripts/sim-test.sh <output dir> [test class or class/test ...]
set -euo pipefail
OUT=$1
shift
FILTER=()
for t in "$@"; do FILTER+=("-only-testing:KlawaUITests/$t"); done
RUNTIME=${RUNTIME:-iOS26.5}
DEVICE=${DEVICE:-iPhone 17 Pro Max}
APP_ID=com.exdede.klawa
mkdir -p "$OUT"

# the app itself stays upright; here it turns so the keyboard can be seen sideways
sed -i '' 's/\[UIInterfaceOrientationPortrait\]/[UIInterfaceOrientationPortrait, UIInterfaceOrientationLandscapeLeft, UIInterfaceOrientationLandscapeRight]/' project.yml
xcodegen generate -q
xcodebuild -project Klawa.xcodeproj -scheme KlawaUITests -configuration Debug -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build-sim ARCHS="$(uname -m)" \
  CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=NO -quiet build-for-testing

UDID=$(xcrun simctl create Klawa "$DEVICE" "$RUNTIME")
defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" >/dev/null
sim() { xcrun simctl spawn "$UDID" "$@"; }
# no "slide to type" introduction over the keyboard; the tests turn Klawa on in Settings (UITests/Setup.swift)
sim defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true
sim defaults write com.apple.keyboard.preferences DidShowGestureKeyboardIntroduction -bool true

# installed ahead of the tests, so iOS has time to find the keyboard inside the app
APP=build-sim/Build/Products/Debug-iphonesimulator/Klawa.app
xcrun simctl install "$UDID" "$APP"
xcrun simctl launch "$UDID" "$APP_ID" >/dev/null
sleep 5
{
  sim pluginkit -m -A -v -p com.apple.keyboard-service
  sim pluginkit -m -A -v | grep -i klawa
  plutil -p "$APP/PlugIns/KlawaKeyboard.appex/Info.plist"
  codesign -dvv --entitlements - "$APP/PlugIns/KlawaKeyboard.appex"
  codesign -dvv --entitlements - "$APP"
  ls -R "$APP" | head -60
  sim log show --last 3m --style compact --predicate 'process IN {"pkd", "lsd", "installd"} AND eventMessage CONTAINS[c] "klawa"' | tail -80
} >"$OUT/keyboard.log" 2>&1 || true
grep -c -i "klawa" "$OUT/keyboard.log" | sed 's/^/SETUP lines about Klawa: /'

# a test asks for light or dark by writing the word to this file (UITests/Setup.swift); XCUIDevice.appearance does nothing here
rm -f /tmp/klawa-appearance
( while true; do
    if [ -s /tmp/klawa-appearance ]; then xcrun simctl ui "$UDID" appearance "$(cat /tmp/klawa-appearance)"; rm -f /tmp/klawa-appearance; fi
    sleep 0.3
  done ) &
WATCHER=$!
trap 'kill $WATCHER' EXIT

STATUS=0
xcodebuild -project Klawa.xcodeproj -scheme KlawaUITests -derivedDataPath build-sim \
  -destination "id=$UDID" -resultBundlePath "$OUT/result.xcresult" ${FILTER[@]+"${FILTER[@]}"} \
  test-without-building >"$OUT/test.log" 2>&1 || STATUS=$?
grep -E "^KEYBOARD |^SETUP |error:|Test Case.*(passed|failed)|\*\* TEST" "$OUT/test.log" || true
mkdir -p "$OUT/shots"
xcrun xcresulttool export attachments --path "$OUT/result.xcresult" --output-path "$OUT/shots" || true
# export names files by UUID; the manifest has the names given in the tests
python3 - "$OUT/shots" <<'PY'
import json, os, re, sys
d = sys.argv[1]
m = os.path.join(d, "manifest.json")
if os.path.exists(m):
    for test in json.load(open(m)):
        for a in test["attachments"]:
            old, name = os.path.join(d, a["exportedFileName"]), a.get("suggestedHumanReadableName", "")
            stem = re.sub(r"[^\w. -]+", "_", name.split("_0_")[0]) # quotes in a name make the artifact upload fail
            if os.path.exists(old) and stem: os.rename(old, os.path.join(d, stem + os.path.splitext(old)[1]))
PY
rm -rf "$OUT/result.xcresult"
exit $STATUS
