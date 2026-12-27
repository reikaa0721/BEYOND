set -euo pipefail
id=${2:-$(head -1 evidence/targets)}
case "$1" in
  ui)
    xcodebuild -scheme BEYOND -configuration Release -derivedDataPath build \
      CURRENT_PROJECT_VERSION="$GITHUB_RUN_NUMBER" ENABLE_TESTABILITY=YES ONLY_ACTIVE_ARCH=YES \
      -destination "id=$id" -parallel-testing-enabled NO -resultBundlePath Results.xcresult \
      test-without-building | tee evidence/test.log
    ;;
  export)
    xcrun xcresulttool get test-results summary --path Results.xcresult > evidence/summary.json
    xcrun xcresulttool export attachments --path Results.xcresult --output-path captures
    mkdir -p evidence/attachments
    cp captures/manifest.json captures/*.png evidence/attachments/
    python3 - "$id" <<'PY'
import json, pathlib, sys
doc = json.loads(pathlib.Path("evidence/summary.json").read_text())
tests = pathlib.Path("evidence/test.log").read_text()
print("Passed:", doc["passedTests"], "failed:", doc["failedTests"], "skipped:", doc["skippedTests"])
assert doc["result"] == "Passed" and doc["passedTests"] > 0
assert doc["failedTests"] == doc["skippedTests"] == 0
assert any(d["device"]["deviceId"] == sys.argv[1] for d in doc["devicesAndConfigurations"])
assert "BEYONDUITests" in tests and "BEYONDTests" in tests
PY
    ;;
  cold)
    # No XCUITest runner shares this simulator. Retain early blank captures.
    exec > >(tee evidence/launch.log) 2>&1
    xcrun swiftc Scripts/Inspect.swift -o inspect
    xcrun simctl bootstatus "$id" -b
    trap 'xcrun simctl shutdown "$id" || true' EXIT
    xcrun simctl install "$id" build/Build/Products/Release-iphonesimulator/BEYOND.app
    for w in 3 4 1; do
      echo "Launch $w on $id"
      start=$SECONDS
      xcrun simctl launch "$id" studio.beyond.window -entered YES -fixture -silent "-world$w"
      echo "Process launch returned after $((SECONDS-start))s"
      for i in {1..35}; do
        sleep 3
        check="evidence/check-$w-$i.png"
        xcrun simctl io "$id" screenshot "$check"
        echo "Sample $i after $((SECONDS-start))s"
        if ./inspect --ready "$check"; then
          mv "$check" "evidence/world$w.png"
          break
        else
          status=$?
          if [ "$status" -ne 2 ]; then exit "$status"; fi
        fi
        if [ $((SECONDS-start)) -gt 180 ]; then exit 2; fi
      done
      test -s "evidence/world$w.png"
      sleep 3
      xcrun simctl io "$id" screenshot "evidence/world$w-repeat.png"
      ps -Ao pid,rss,%cpu,comm | grep BEYOND >> evidence/resources.log || true
      xcrun simctl terminate "$id" studio.beyond.window
    done
    ./inspect evidence/world3 evidence/world4 evidence/world1 | tee evidence/contrast.txt
    xcrun simctl spawn "$id" log show --info --last 30m --predicate \
      'subsystem == "studio.beyond.window" AND category == "renderer"' > evidence/renderer.log || true
    ;;
  *) echo "Usage: bash Scripts/test.sh {ui|export|cold} [simulator UDID]" >&2; exit 64 ;;
esac
