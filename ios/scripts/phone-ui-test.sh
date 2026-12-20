#!/usr/bin/env bash
# Runs the iPhone UI tests that walk every screen. TestFlight waits for this script.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "${ROOT}"

pick_iphone() {
  python3 - "$1" <<'PY'
import json, subprocess, sys
want = sys.argv[1]
raw = subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"], text=True)
data = json.loads(raw)
iphones = []
for runtime, devices in data.get("devices", {}).items():
    if "iOS" not in runtime:
        continue
    for device in devices:
        name = device.get("name", "")
        if name.startswith("iPhone") and device.get("isAvailable", True):
            iphones.append((name, device["udid"]))
def first(pred):
    for name, udid in iphones:
        if pred(name):
            return name, udid
    return None
if want == "small":
    found = first(lambda name: "SE" in name) or first(lambda name: "mini" in name.lower()) or (iphones[0] if iphones else None)
elif want == "large":
    found = first(lambda name: "Pro Max" in name) or first(lambda name: name.endswith("Plus")) or (iphones[-1] if iphones else None)
else:
    found = iphones[0] if iphones else None
if not found:
    raise SystemExit("No available iPhone simulator")
print(found[1])
print(found[0], file=sys.stderr)
PY
}

defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false
mkdir -p build/phone-ui-screenshots
export LOJO_UI_SCREENSHOTS="${ROOT}/build/phone-ui-screenshots"
UDID="$(pick_iphone small)"
export LOJO_UI_DEVICE=small

# The first xcodebuild launch times out when SpringBoard is still coming up.
# Boot only the phone under test. A second booted simulator makes xcodebuild
# report that no simulator destination is available.
shutdown_other_simulators() {
  local keep="$1"
  xcrun simctl list devices booted -j | python3 -c '
import json, sys
keep = sys.argv[1]
data = json.load(sys.stdin)
for devices in data.get("devices", {}).values():
    for device in devices:
        if device.get("state") == "Booted" and device.get("udid") != keep:
            print(device["udid"])
' "${keep}" | while read -r other; do
    xcrun simctl shutdown "${other}" || true
  done
}
boot_simulator() {
  shutdown_other_simulators "$1"
  xcrun simctl boot "$1" || true
  xcrun simctl bootstatus "$1" -b
}
boot_simulator "${UDID}"
run_phone() {
  xcodebuild test \
    -project LojoMail.xcodeproj \
    -scheme LojoMailUI \
    -destination "platform=iOS Simulator,id=${UDID}" \
    -derivedDataPath build/DerivedDataUI \
    -resultBundlePath build/phone-ui-screenshots/LojoMailUI.xcresult \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_IDENTITY="-" \
    DEVELOPMENT_TEAM=""
}

set +e
run_phone
status=$?
set -e
# Exit 70 means xcodebuild never found the simulator. A finished suite that
# failed is a real result: running it again doubles a long job and the macOS
# workflow is cancelled at 110 minutes.
if [[ "${status}" -eq 70 ]]; then
  echo "Phone UI tests could not use the simulator (status ${status}). Rebooting and trying once more." >&2
  xcrun simctl shutdown "${UDID}" || true
  sleep 2
  xcrun simctl boot "${UDID}" || true
  xcrun simctl bootstatus "${UDID}" -b || true
  rm -rf build/phone-ui-screenshots/LojoMailUI.xcresult
  set +e
  run_phone
  status=$?
  set -e
fi
if [[ "${status}" -ne 0 ]]; then
  exit "${status}"
fi

LARGE="$(pick_iphone large)"
if [[ "${LARGE}" != "${UDID}" ]]; then
  echo "Reading HTML fixtures again on the large phone."
  boot_simulator "${LARGE}"
  export LOJO_UI_DEVICE=large
  run_large() {
    xcodebuild test \
      -project LojoMail.xcodeproj \
      -scheme LojoMailUI \
      -destination "platform=iOS Simulator,id=${LARGE}" \
      -derivedDataPath build/DerivedDataUI \
      -resultBundlePath build/phone-ui-screenshots/LojoMailUI-large.xcresult \
      -only-testing:LojoMailUITests/HTMLReadabilityUITests \
      CODE_SIGNING_ALLOWED=NO \
      CODE_SIGNING_REQUIRED=NO \
      CODE_SIGN_IDENTITY="-" \
      DEVELOPMENT_TEAM=""
  }
  set +e
  run_large
  large_status=$?
  set -e
  if [[ "${large_status}" -eq 70 ]]; then
    echo "The large phone was missing from xcodebuild's destinations. Booting it alone and trying once more." >&2
    boot_simulator "${LARGE}"
    rm -rf build/phone-ui-screenshots/LojoMailUI-large.xcresult
    run_large
  elif [[ "${large_status}" -ne 0 ]]; then
    exit "${large_status}"
  fi
else
  echo "Only one iPhone simulator is available, so the HTML fixtures were checked at one size."
fi
