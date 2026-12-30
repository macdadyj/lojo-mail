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

# A second booted simulator can stall the web view. Keep only the phone under test.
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

boot_phone() {
  local udid="$1"
  shutdown_other_simulators "${udid}"
  xcrun simctl boot "${udid}" || true
  xcrun simctl bootstatus "${udid}" -b || true
}

boot_phone "${UDID}"

# Prints LojoMailUITests/Class/testName for each failed XCTest case in the log.
failed_tests() {
  python3 - "$1" <<'PY'
import re, sys
text = open(sys.argv[1], errors="replace").read()
found = []
for match in re.finditer(r"Test Case '-\[(\S+) (\S+)\]' failed", text):
    ident = "/".join(match.group(1).split(".") + [match.group(2)])
    if ident not in found:
        found.append(ident)
print("\n".join(found))
PY
}

run_phone() {
  local udid="$1"
  local result="$2"
  local log="$3"
  shift 3
  set +e
  xcodebuild test \
    -project LojoMail.xcodeproj \
    -scheme LojoMailUI \
    -destination "platform=iOS Simulator,id=${udid}" \
    -derivedDataPath build/DerivedDataUI \
    -resultBundlePath "${result}" \
    "$@" \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_IDENTITY="-" \
    DEVELOPMENT_TEAM="" \
    2>&1 | tee "${log}"
  local status=${PIPESTATUS[0]}
  set -e
  return "${status}"
}

# One retry, and only the tests that failed. A build failure has no test names, so it is not rerun.
retry_failed() {
  local udid="$1"
  local log="$2"
  local result="$3"
  shift 3
  local failed
  failed="$(failed_tests "${log}")"
  if [[ -z "${failed}" ]]; then
    echo "Phone UI tests failed before any test case failed. Not retrying the whole suite." >&2
    return 1
  fi
  echo "Phone UI tests failed. Rebooting the simulator and retrying only:" >&2
  echo "${failed}" >&2
  xcrun simctl shutdown "${udid}" || true
  sleep 2
  boot_phone "${udid}"
  local only=()
  local ident
  while IFS= read -r ident; do
    [[ -n "${ident}" ]] || continue
    only+=("-only-testing:${ident}")
  done <<< "${failed}"
  rm -rf "${result}"
  run_phone "${udid}" "${result}" "${log%.log}-retry.log" "${only[@]}" "$@"
}

if ! run_phone "${UDID}" build/phone-ui-screenshots/LojoMailUI.xcresult build/phone-ui-screenshots/small.log; then
  retry_failed "${UDID}" build/phone-ui-screenshots/small.log build/phone-ui-screenshots/LojoMailUI-retry.xcresult
fi

LARGE="$(pick_iphone large)"
if [[ "${LARGE}" != "${UDID}" ]]; then
  echo "Reading HTML fixtures again on the large phone."
  boot_phone "${LARGE}"
  export LOJO_UI_DEVICE=large
  if ! run_phone "${LARGE}" build/phone-ui-screenshots/LojoMailUI-large.xcresult build/phone-ui-screenshots/large.log \
    -only-testing:LojoMailUITests/HTMLReadabilityUITests; then
    retry_failed "${LARGE}" build/phone-ui-screenshots/large.log build/phone-ui-screenshots/LojoMailUI-large-retry.xcresult
  fi
else
  echo "Only one iPhone simulator is available, so the HTML fixtures were checked at one size."
fi
