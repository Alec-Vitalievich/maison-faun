#!/bin/bash
# Compatible with macOS Bash 3.2. No signing secrets, network services or account required.
set -eu
cd "$(dirname "$0")"
root="$PWD"
out="$root/IPA-Output"
work=""
finish(){
    status=$?
    if [[ -n "$work" && -d "$work" ]]; then rm -rf "$work"; fi
    if [[ -t 0 ]]; then
        if [[ -d "$out" ]]; then open "$out" || true; fi
        read -r -p 'Press Return to close. ' unused || true
    fi
    return "$status"
}
trap finish EXIT
if [[ "$(uname -s)" != Darwin ]]; then echo 'Run this on a Mac with Xcode installed.'; exit 1; fi
if [[ ! -d "$(xcode-select -p 2>/dev/null || true)/Platforms/iPhoneOS.platform" && -d /Applications/Xcode.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
if ! xcodebuild -version || ! xcrun --sdk iphoneos --show-sdk-path; then
    echo 'Open the full Xcode app and finish installing its iOS components, then run this again.'; exit 1
fi
faun="${1:-}"
if [[ $# -eq 0 && -t 0 ]]; then
    read -r -p 'Main bundle ID (Return for project default): ' faun
fi
for id in "$faun"; do
    if [[ -n "$id" && ! "$id" =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]]; then echo 'Invalid app ID. Enter a bundle identifier like com.example.myapp.'; exit 1; fi
done
mkdir -p "$out"
work="$(mktemp -d "${TMPDIR:-/tmp}/iPhoneTesting.XXXXXXXX")"
readkey(){ /usr/libexec/PlistBuddy -c "Print :$2" "$1/Info.plist"; }
validate(){
    local bundle="$1" exe
    exe="$(readkey "$bundle" CFBundleExecutable)"
    [[ "$(readkey "$bundle" CFBundleSupportedPlatforms:0)" == iPhoneOS ]] || { echo 'Wrong platform'; exit 1; }
    [[ -f "$bundle/$exe" ]] || { echo 'Missing executable'; exit 1; }
    xcrun lipo "$bundle/$exe" -verify_arch arm64
}
build(){
    local folder="$1" target="$2" label="$3" id="$4" key="$5" dest="$work/$3"
    local app="$dest/Derived/Build/Products/Release-iphoneos/$target.app"
    local flags=()
    if [[ -n "$id" ]]; then flags+=("$key=$id"); fi
    mkdir -p "$dest/Payload"
    xcodebuild -project "$root/$folder/$target.xcodeproj" -scheme "$target" -configuration Release \
      -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath "$dest/Derived" \
      CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY= ${flags[@]+"${flags[@]}"} build
    validate "$app"
    local appid
    appid="$(readkey "$app" CFBundleIdentifier)"
    if [[ -n "$id" && "$appid" != "$id" ]]; then echo 'Unexpected bundle ID'; exit 1; fi
    if [[ "$target" == PurlBloom ]]; then
        local ext="$app/PlugIns/PurlBloomLiveActivity.appex"
        validate "$ext"
        [[ "$(readkey "$ext" CFBundleIdentifier)" == "$appid.LiveActivity" ]] || { echo 'Unexpected extension ID'; exit 1; }
    fi
    ditto "$app" "$dest/Payload/$target.app"
    cd "$dest"
    ditto -c -k --norsrc --noextattr --keepParent Payload "$label.ipa"
    unzip -tq "$label.ipa"
    unzip -Z1 "$label.ipa" | grep -Fx "Payload/$target.app/$(readkey "$app" CFBundleExecutable)"
    mv -f "$label.ipa" "$out/$label.ipa"
}
failures=0
run_build(){
    local log="$out/$3.log"
    echo "Building $3…"
    set +e
    (set -e; build "$@") >"$log" 2>&1
    local status=$?
    set -e
    if [[ $status -eq 0 ]]; then echo "Created $out/$3.ipa"; else
        echo "Could not build $3. Check $log. Any older IPA is unchanged."
        grep -i 'error:' "$log" | head -8
        tail -8 "$log"
        failures=$((failures+1))
    fi
}
run_build . PurlBloom MaisonFaun "$faun" PB_BUNDLE_ID
exit "$failures"
