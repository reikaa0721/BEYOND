set -euo pipefail
root=$PWD/evidence
common=(-scheme BEYOND -configuration Release -derivedDataPath build "CURRENT_PROJECT_VERSION=$GITHUB_RUN_NUMBER" ENABLE_TESTABILITY=YES ONLY_ACTIVE_ARCH=YES)
id=$(head -1 evidence/targets)
xcrun simctl boot "$id" || true
xcodebuild "${common[@]}" -destination "id=$id" build-for-testing | tee evidence/build.log
app=build/Build/Products/Release-iphonesimulator/BEYOND.app
test -s "$app/default.metallib"
