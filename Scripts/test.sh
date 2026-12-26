set -euo pipefail
root=$PWD/evidence
common=(-scheme BEYOND -configuration Release -derivedDataPath build "CURRENT_PROJECT_VERSION=$GITHUB_RUN_NUMBER" ENABLE_TESTABILITY=YES)
id=$(head -1 evidence/targets)
xcrun simctl boot "$id" || true
xcodebuild "${common[@]}" -destination "id=$id" build-for-testing | tee evidence/build.log
app=build/Build/Products/Release-iphonesimulator/BEYOND.app
test -s "$app/default.metallib"
for id in $(cat evidence/targets); do
  out="$root/$id"
  mkdir -p "$out"
  xcrun simctl bootstatus "$id" -b
  xcrun simctl install "$id" "$app"
  for w in 0 1 2; do
    xcrun simctl launch --terminate-running-process "$id" studio.beyond.window -entered YES -fixture -silent "-world$w" | tee -a "$out/launch.log"
    sleep 5
    xcrun simctl io "$id" screenshot "$out/world$w.png"
    xcrun simctl spawn "$id" launchctl list | grep studio.beyond.window | tee -a "$out/launch.log"
  done
  xcrun simctl terminate "$id" studio.beyond.window
  set +e
  xcodebuild "${common[@]}" -destination "id=$id" -parallel-testing-enabled NO -resultBundlePath "$out/tests.xcresult" test-without-building | tee "$out/test.log"
  result=$?
  xcrun xcresulttool get test-results summary --path "$out/tests.xcresult" > "$out/summary.json"
  xcrun simctl spawn "$id" log show --last 10m --predicate 'process == "BEYOND"' > "$out/runtime.log"
  xcrun simctl shutdown "$id"
  set -e
  if [ "$result" != 0 ]; then exit "$result"; fi
done
