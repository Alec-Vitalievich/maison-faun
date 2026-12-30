set -eo pipefail
S=/tmp/faun; mkdir -p $S/shots; REPO=$PWD
BID=com.yourname.purlbloom
APP=Build/Products/Debug-iphonesimulator/PurlBloom.app
STEP=$1
exec > >(tee -a $S/run.log) 2>&1
xcodebuild -version
gem list -i xcodeproj >/dev/null || sudo gem install xcodeproj -N
LINE=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
d=json.load(sys.stdin)['devices']
r=max((k for k in d if 'iOS' in k and any('iPhone' in x['name'] for x in d[k])),key=lambda k:[int(n) for n in k.rsplit('iOS-',1)[1].split('-')])
x=[x for x in d[r] if 'iPhone' in x['name'] and 'Pro' in x['name']] or [x for x in d[r] if 'iPhone' in x['name']]
print(x[0]['udid'],r,x[0]['name'])")
echo "$LINE"; SIM=${LINE%% *}; DEST="platform=iOS Simulator,id=$SIM"
[ -d /tmp/faun-old ] || git worktree add -q /tmp/faun-old 8d2aeb5
[ -d $S/old/$APP ] || (cd /tmp/faun-old && xcodebuild -quiet -project PurlBloom.xcodeproj -scheme PurlBloom -configuration Debug -destination "$DEST" -derivedDataPath $S/old CODE_SIGNING_ALLOWED=NO build) 
[ -d $S/new/$APP ] || xcodebuild -quiet -project PurlBloom.xcodeproj -scheme PurlBloom -destination "$DEST" -derivedDataPath $S/new CODE_SIGNING_ALLOWED=NO build-for-testing
[ "$STEP" = build ] && exit 0
ruby ci/project.rb
xcodebuild -quiet -project $S/Flows.xcodeproj -scheme Flows -destination "$DEST" -derivedDataPath $S/flows build-for-testing
xcrun simctl bootstatus $SIM -b | tail -1
FAILED=""
flow() { # name, then tests
  local a=(); for t in "$@"; do a+=("-only-testing:Flows/Flows/$t"); done
  echo "== $*"
  xcodebuild test-without-building -project $S/Flows.xcodeproj -scheme Flows -destination "$DEST" -derivedDataPath $S/flows -test-timeouts-enabled YES -default-test-execution-time-allowance 900 -maximum-test-execution-time-allowance 900 "${a[@]}" > $S/flow.out 2>&1; local st=$?
  grep -E "error:|Test Case|Executed|SPOKE" $S/flow.out
  (bash ci/save.sh) >/dev/null 2>&1 || true
  return $st
}
if [ -z "$ONLY" ]; then
echo "== Xcode tests"
xcodebuild test-without-building -xctestrun "$(ls $S/new/Build/Products/*.xctestrun | head -1)" -destination "$DEST" -derivedDataPath $S/unit > $S/unit.out 2>&1 || FAILED+=" xcode-tests"
grep -E "error:|failed|Executed|PHOTO TEST" $S/unit.out || true
(bash ci/save.sh) >/dev/null 2>&1 || true
xcrun simctl uninstall $SIM $BID || true
fi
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
for t in ${ONLY:-testReadAloud testCalculator testStashUpdate testProgressChart testForms}; do flow $t || FAILED+=" $t"; done
xcrun simctl terminate $SIM $BID || true; sleep 2
python3 ci/state.py dark "$BOX"
if [ -n "$ONLY" ]; then
xcrun simctl ui $SIM appearance dark; for t in $ONLY; do case $t in testForms) flow testFormsDark || FAILED+=" testFormsDark";; esac; done
else
flow testDarkMarks || FAILED+=" testDarkMarks"
xcrun simctl ui $SIM appearance dark; flow testLooksDark || FAILED+=" testLooksDark"; flow testFormsDark || FAILED+=" testFormsDark"
xcrun simctl ui $SIM appearance light; xcrun simctl ui $SIM content_size accessibility-extra-large
flow testLooksLarge || FAILED+=" testLooksLarge"
xcrun simctl ui $SIM content_size large
flow testAddPattern || FAILED+=" testAddPattern"
fi
[ -z "$FAILED" ] && echo "ALL PASSED" || { echo "FAILED:$FAILED"; exit 1; }
