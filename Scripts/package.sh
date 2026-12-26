set -euo pipefail
test "$(git rev-parse HEAD)" = "$GITHUB_SHA"
mkdir -p delivery Payload
xcodebuild -scheme BEYOND -configuration Release -destination 'generic/platform=iOS' -derivedDataPath build CURRENT_PROJECT_VERSION="$GITHUB_RUN_NUMBER" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO ARCHS=arm64 build | tee delivery/device.log
ditto -ck --keepParent build/Build/Products/Release-iphoneos/BEYOND.app.dSYM delivery/BEYOND.dSYM.zip
ditto build/Build/Products/Release-iphoneos/BEYOND.app Payload/BEYOND.app
zip -qry delivery/BEYOND.ipa Payload
unzip -tq delivery/BEYOND.ipa
mkdir -p audit
unzip -q delivery/BEYOND.ipa -d audit
(
cd audit/Payload/BEYOND.app
echo "$GITHUB_SHA · Release · $GITHUB_RUN_NUMBER"
plutil -lint Info.plist
key() { plutil -extract "$1" raw Info.plist; }
test "$(key CFBundleIdentifier)" = studio.beyond.window
test "$(key CFBundleExecutable)" = BEYOND
test "$(key MinimumOSVersion)" = 17.0
test "$(key CFBundleVersion)" = "$GITHUB_RUN_NUMBER"
test "$(key DTPlatformName)" = iphoneos
test -n "$(key NSCameraUsageDescription)"
test -n "$(key NSMotionUsageDescription)"
test -x BEYOND && test -s BEYOND || exit 1
test -s Assets.car
test -s default.metallib
test ! -e embedded.mobileprovision
test ! -d _CodeSignature
plutil -p Info.plist
file BEYOND default.metallib
lipo -verify_arch arm64 BEYOND
otool -L BEYOND
otool -L BEYOND | tail -n +2 | awk '$1 !~ /^\/(System|usr)\// && $1 !~ /^@rpath\/libswift/ {exit 1}'
if codesign -dv BEYOND 2> signature.log; then cat signature.log; exit 1; fi
cat signature.log
grep -q "not signed" signature.log
codesign -d --entitlements :- BEYOND 2>&1 || true
echo "Unsigned · requires personal signing · PASS"
) | tee delivery/audit.txt
cd delivery
shasum -a 256 BEYOND.ipa | tee SHA256SUMS
