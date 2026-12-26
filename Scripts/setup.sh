set -euo pipefail
mkdir -p evidence
exec > >(tee evidence/environment.txt) 2>&1
ls /Applications | grep Xcode
xcodebuild -version
xcodebuild -showsdks
if ! xcrun -sdk iphoneos metal --version; then xcodebuild -downloadComponent MetalToolchain; fi
xcrun simctl list runtimes
xcrun simctl list devices available
xcrun simctl list devices available -j > evidence/devices.json
python3 - <<'PY'
import json
devices=json.load(open('evidence/devices.json'))['devices']
for runtime in sorted((r for r in devices if '.iOS-' in r),key=lambda r:tuple(map(int,r.split('iOS-')[1].split('-'))),reverse=True):
    phones=sorted((d for d in devices[runtime] if d['name'].startswith('iPhone')),key=lambda d:('SE' not in d['name'], 'Max' in d['name'], d['name']))
    if len(phones)>=2:
        with open('evidence/targets','w') as f:
            for d in (phones[0],phones[-1]):
                print(runtime,d['name'])
                print(d['udid'],file=f)
        break
else: raise RuntimeError('Need two iPhone simulators')
PY
curl --retry 3 -fsSL https://github.com/yonaskolb/XcodeGen/releases/download/2.44.1/xcodegen.zip -o "$RUNNER_TEMP/gen.zip"
echo "a2e905fb68446e9bb4008cdfe2e13e3f176d0cbcca828b71770f8e53fca91b73  $RUNNER_TEMP/gen.zip" | shasum -a 256 -c -
unzip -qo "$RUNNER_TEMP/gen.zip" -d "$RUNNER_TEMP"
"$RUNNER_TEMP/xcodegen/bin/xcodegen" generate
