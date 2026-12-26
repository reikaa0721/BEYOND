set -euo pipefail
id=$(head -1 evidence/targets)
xcrun simctl boot "$id" || true
xcodebuild -scheme BEYOND -configuration Release -destination "id=$id" -derivedDataPath build build | tee evidence/build.log
xcrun simctl bootstatus "$id" -b
xcrun simctl install "$id" build/Build/Products/Release-iphonesimulator/BEYOND.app
xcrun simctl launch "$id" studio.beyond.window
sleep 4
xcrun simctl io "$id" screenshot evidence/launch.png
