set -eo pipefail
S=/tmp/faun; mkdir -p $S/shots; REPO=$PWD
BID=com.yourname.purlbloom
exec > >(tee $S/run.log) 2>&1
xcodebuild -version
gem list -i xcodeproj >/dev/null || sudo gem install xcodeproj -N
LINE=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
d=json.load(sys.stdin)['devices']
r=max((k for k in d if 'iOS' in k and any('iPhone' in x['name'] for x in d[k])),key=lambda k:[int(n) for n in k.rsplit('iOS-',1)[1].split('-')])
x=[x for x in d[r] if 'iPhone' in x['name'] and 'Pro' in x['name']] or [x for x in d[r] if 'iPhone' in x['name']]
print(x[0]['udid'],r,x[0]['name'])")
echo "$LINE"; SIM=${LINE%% *}; DEST="platform=iOS Simulator,id=$SIM"
xcrun simctl boot $SIM & 
git worktree add -q /tmp/faun-old origin/main
(cd /tmp/faun-old && xcodebuild -quiet -project PurlBloom.xcodeproj -scheme PurlBloom -configuration Debug -destination "$DEST" -derivedDataPath $S/old CODE_SIGNING_ALLOWED=NO build) 
xcodebuild -quiet -project PurlBloom.xcodeproj -scheme PurlBloom -destination "$DEST" -derivedDataPath $S/new CODE_SIGNING_ALLOWED=NO build-for-testing
ruby ci/project.rb
xcodebuild -quiet -project $S/Flows.xcodeproj -scheme Flows -destination "$DEST" -derivedDataPath $S/flows build-for-testing
wait; xcrun simctl bootstatus $SIM -b
FAILED=""
flow() { # name, then tests
  local a=(); for t in "$@"; do a+=("-only-testing:Flows/Flows/$t"); done
  echo "== $*"
  xcodebuild test-without-building -project $S/Flows.xcodeproj -scheme Flows -destination "$DEST" -derivedDataPath $S/flows "${a[@]}" 2>&1 | grep -E "error:|Test Case|Executed" || true
  [ "${PIPESTATUS[0]}" = 0 ] || return 1
}
APP=Build/Products/Debug-iphonesimulator/PurlBloom.app
xcrun simctl install $SIM $S/old/$APP
flow testSeed || { echo "SEED FAILED"; exit 1; }
xcrun simctl terminate $SIM $BID || true
BOX=$(xcrun simctl get_app_container $SIM $BID data)
sips -s format jpeg docs/preview.png --out $S/pic.jpg >/dev/null
python3 ci/state.py seed "$BOX" $S/pic.jpg
xcrun simctl spawn $SIM defaults write $BID homeBannerRevision -string seeded
flow testKnitMore || { echo "SEED 2 FAILED"; exit 1; }
xcrun simctl terminate $SIM $BID || true; sleep 2
python3 ci/state.py save "$BOX" $S/before.json
xcrun simctl install $SIM $S/new/$APP
/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$(xcrun simctl get_app_container $SIM $BID app)/Info.plist"
flow testOpensAfterUpdate || FAILED+=" opens"
xcrun simctl terminate $SIM $BID || true; sleep 2
BOX=$(xcrun simctl get_app_container $SIM $BID data)
python3 ci/state.py compare "$BOX" $S/before.json || FAILED+=" saved-data"
for t in testReadAloud testCalculator testStashUpdate testProgressChart testAddPattern; do flow $t || FAILED+=" $t"; done
xcrun simctl terminate $SIM $BID || true; sleep 2
python3 ci/state.py dark "$BOX"
flow testDarkMarks || FAILED+=" testDarkMarks"
xcrun simctl ui $SIM appearance dark; flow testLooksDark || FAILED+=" testLooksDark"
xcrun simctl ui $SIM appearance light; xcrun simctl ui $SIM content_size accessibility-extra-large
flow testLooksLarge || FAILED+=" testLooksLarge"
xcrun simctl ui $SIM content_size large
echo "== Xcode tests"
xcodebuild test-without-building -project PurlBloom.xcodeproj -scheme PurlBloom -destination "$DEST" -derivedDataPath $S/new 2>&1 | grep -E "error:|failed|Executed" || true
[ "${PIPESTATUS[0]}" = 0 ] || FAILED+=" xcode-tests"
[ -z "$FAILED" ] && echo "ALL PASSED" || { echo "FAILED:$FAILED"; exit 1; }
