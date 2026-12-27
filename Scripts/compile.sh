set -euo pipefail
id=${1:-$(head -1 evidence/targets)}
git rev-parse HEAD | tee evidence/source.txt
test "$(cat evidence/source.txt)" = "${GITHUB_SHA:-$(git rev-parse HEAD)}"
# Let Xcode control the simulator during tests. Manually booting before the
# build races simulator initialization on heavily loaded hosted runners.
xcodebuild -scheme BEYOND -configuration Release -derivedDataPath build \
  CURRENT_PROJECT_VERSION="$GITHUB_RUN_NUMBER" ENABLE_TESTABILITY=YES ONLY_ACTIVE_ARCH=YES \
  -destination "id=$id" build-for-testing | tee evidence/build.log
test -s build/Build/Products/Release-iphonesimulator/BEYOND.app/default.metallib
