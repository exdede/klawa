#!/bin/bash
# Runs the UI tests on an iOS simulator with Klawa enabled as the first keyboard and full access on.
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
sed -i '' 's/\[UIInterfaceOrientationPortrait\]/[UIInterfaceOrientationPortrait, UIInterfaceOrientationLandscapeLeft]/' project.yml
xcodegen generate -q
xcodebuild -project Klawa.xcodeproj -scheme KlawaUITests -configuration Debug -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build-sim ARCHS=arm64 \
  CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=NO -quiet build-for-testing

UDID=$(xcrun simctl create Klawa "$DEVICE" "$RUNTIME")
defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" >/dev/null
xcrun simctl install "$UDID" build-sim/Build/Products/Debug-iphonesimulator/Klawa.app
sim() { xcrun simctl spawn "$UDID" "$@"; }
sim defaults write .GlobalPreferences AppleKeyboards -array "$APP_ID.keyboard" "en_US@sw=QWERTY;hw=Automatic" "emoji@sw=Emoji"
sim defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true
sim defaults write com.apple.keyboard.preferences DidShowGestureKeyboardIntroduction -bool true
TCC=~/Library/Developer/CoreSimulator/Devices/$UDID/data/Library/TCC/TCC.db
sqlite3 "$TCC" "INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, flags) VALUES ('kTCCServiceKeyboardNetwork', '$APP_ID', 0, 2, 2, 1, 0);" || sqlite3 "$TCC" .schema
xcrun simctl shutdown "$UDID"
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" >/dev/null
sim defaults read .GlobalPreferences AppleKeyboards

STATUS=0
xcodebuild -project Klawa.xcodeproj -scheme KlawaUITests -derivedDataPath build-sim \
  -destination "id=$UDID" -resultBundlePath "$OUT/result.xcresult" ${FILTER[@]+"${FILTER[@]}"} \
  test-without-building >"$OUT/test.log" 2>&1 || STATUS=$?
grep -E "^KEYBOARD |error:|Test Case.*(passed|failed)|\*\* TEST" "$OUT/test.log" || true
mkdir -p "$OUT/shots"
xcrun xcresulttool export attachments --path "$OUT/result.xcresult" --output-path "$OUT/shots" || true
# export names files by UUID; the manifest has the names given in the tests
python3 - "$OUT/shots" <<'PY'
import json, os, sys
d = sys.argv[1]
m = os.path.join(d, "manifest.json")
if os.path.exists(m):
    for test in json.load(open(m)):
        for a in test["attachments"]:
            old, name = os.path.join(d, a["exportedFileName"]), a.get("suggestedHumanReadableName", "")
            stem = name.split("_0_")[0]
            if os.path.exists(old) and stem: os.rename(old, os.path.join(d, stem + os.path.splitext(old)[1]))
PY
rm -rf "$OUT/result.xcresult"
exit $STATUS
