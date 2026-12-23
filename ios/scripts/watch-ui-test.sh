#!/usr/bin/env bash
# Watch unit tests and UI tests. The watchos job in the iOS workflow runs this script first.
# The iPhone job runs afterward. TestFlight waits for both jobs.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "${ROOT}"

pick_watch() {
  python3 - <<'PY'
import json, subprocess
raw = subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"], text=True)
data = json.loads(raw)
watches = []
for runtime, devices in data.get("devices", {}).items():
    if "watchOS" not in runtime:
        continue
    for device in devices:
        name = device.get("name", "")
        if device.get("isAvailable", True) and "Apple Watch" in name:
            watches.append((name, device["udid"]))
if not watches:
    raise SystemExit("No available Apple Watch simulator")
# Prefer a 45/46 mm class watch when the runner has more than one.
preferred = next((item for item in watches if "46" in item[0] or "45" in item[0] or "Ultra" in item[0]), watches[0])
print(preferred[1])
print(preferred[0], file=__import__("sys").stderr)
PY
}

if [[ ! -d LojoMail.xcodeproj ]]; then
  xcodegen generate
fi

UDID="$(pick_watch)"
mkdir -p build/watch-ui-screenshots

run_watch() {
  xcodebuild test \
    -project LojoMail.xcodeproj \
    -scheme LojoMailWatch \
    -destination "platform=watchOS Simulator,id=${UDID}" \
    -derivedDataPath build/DerivedDataWatch \
    -resultBundlePath build/watch-ui-screenshots/LojoMailWatch.xcresult \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_IDENTITY="-" \
    DEVELOPMENT_TEAM=""
}

set +e
run_watch
status=$?
set -e
if [[ "${status}" -ne 0 ]]; then
  echo "Watch tests failed (status ${status}). Rebooting the simulator and trying once more." >&2
  xcrun simctl shutdown "${UDID}" || true
  sleep 2
  xcrun simctl boot "${UDID}" || true
  xcrun simctl bootstatus "${UDID}" -b || true
  rm -rf build/watch-ui-screenshots/LojoMailWatch.xcresult
  run_watch
fi
