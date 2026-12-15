#!/usr/bin/env bash
# Shared iOS build steps. Run from the repository root.
set -eo pipefail

tool="$HOME/.cache/harbor/xcodegen-2.49.0"
temp_dir="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"

case "${1:-}" in
  restore-firebase)
    if [ -n "${FIREBASE_PLIST_BASE64:-}" ]; then
      printf '%s' "${FIREBASE_PLIST_BASE64:-}" | base64 --decode > Harbor/GoogleService-Info.plist
    else
      echo "Firebase configuration not supplied; Harbor analytics will remain disabled"
    fi
    ;;

  install-xcodegen)
    if [ ! -x "$tool/xcodegen/bin/xcodegen" ]; then
      mkdir -p "$tool"
      archive="$temp_dir/xcodegen-2.49.0.zip"
      curl --fail --silent --show-error --location --retry 3 \
        --output "$archive" https://github.com/yonaskolb/XcodeGen/releases/download/2.49.0/xcodegen.zip
      printf '%s  %s\n' 'ae5598b33a19ad1e23e775d6648f97375c3529c970905f489358a21055b65e53' "$archive" | shasum -a 256 -c -
      unzip -qo "$archive" -d "$tool"
    fi
    "$tool/xcodegen/bin/xcodegen" --version
    ;;

  generate-project)
    "$tool/xcodegen/bin/xcodegen" generate
    ;;

  stamp-commit)
    COMMIT="$(git rev-parse --short HEAD)"
    sed -i '' "s/static let gitCommit = \"unknown\"/static let gitCommit = \"${COMMIT}\"/" Harbor/Core/Support/HarborBuildInfo.swift
    grep -n "gitCommit" Harbor/Core/Support/HarborBuildInfo.swift
    ;;

  install-pods)
    if [ -f Podfile.lock ]; then
      pod install
    else
      pod install --repo-update
    fi
    ;;

  resolve-packages)
    log="$temp_dir/harbor-swift-packages.log"
    for attempt in 1 2 3; do
      if xcodebuild -resolvePackageDependencies -workspace Harbor.xcworkspace -scheme Harbor \
          -derivedDataPath "$HOME/Library/Developer/Xcode/DerivedData/HarborCI" 2>&1 | tee "$log"; then
        exit 0
      fi
      if [ "$attempt" -eq 3 ] || ! grep -Eiq 'could not resolve host|connection reset|timed out|HTTP (429|5[0-9]{2})|remote end hung up' "$log"; then
        exit 1
      fi
      echo "Retrying after a temporary dependency network error (attempt $attempt)"
      sleep "$((attempt * 15))"
    done
    ;;

  prepare-playback)
    # Regenerate with .github/scripts/playback-fixtures.sh.
    printf '%s  %s\n' '2625a6e0bf9b03cb90767c3c4e2e04084a100b48b62e81263214312eec4159aa' '.github/fixtures/harbor-playback.zip' | shasum -a 256 -c -
    mkdir -p build/playback-media
    unzip -qo .github/fixtures/harbor-playback.zip -d build/playback-media
    ;;

  test-iphone)
    mkdir -p build
    python3 .github/scripts/playback-server.py build/playback-media > build/playback-server.log 2>&1 &
    server=$!
    trap 'kill "$server" 2>/dev/null || true' EXIT

    for endpoint in \
      'http://127.0.0.1:18765/test-addon/stream/movie/mp4.json?token=a%2Fb%3D&mode=x%26y' \
      'http://127.0.0.1:18765/test-addon/stream/movie/mkv.json?token=a%2Fb%3D&mode=x%26y' \
      'http://127.0.0.1:18765/test-addon/stream/movie/hls.json?token=a%2Fb%3D&mode=x%26y' \
      'http://127.0.0.1:18765/test-addon/stream/movie/dash.json?token=a%2Fb%3D&mode=x%26y' \
      'http://127.0.0.1:18765/hls/index.m3u8' \
      'http://127.0.0.1:18765/dash/index.mpd'
    do
      curl --silent --show-error --fail --location --retry 5 --retry-connrefused --retry-delay 1 \
        "$endpoint" >/dev/null
    done
    test "$(curl --silent --show-error --output /dev/null --write-out '%{http_code}' --range 0-63 'http://127.0.0.1:18765/direct.mp4')" = "206"
    test "$(curl --silent --show-error --location --output /dev/null --write-out '%{http_code}' --range 0-63 'http://127.0.0.1:18765/redirect?token=a%2Fb%3D&mode=x%26y')" = "206"
    echo "Playback fixture server verified for all routes (including HTTP 206 Range & redirect)"

    only_testing_args=()
    read -r -a test_targets <<< "${TEST_FILTER:-}"
    for target in "${test_targets[@]}"; do
      only_testing_args+=("-only-testing:${target}")
    done

    status=0
    if ! xcodebuild -derivedDataPath "$HOME/Library/Developer/Xcode/DerivedData/HarborCI" -workspace Harbor.xcworkspace \
      -scheme Harbor \
      -configuration Debug \
      -destination "platform=iOS Simulator,id=$IPHONE_SIMULATOR_UDID" \
      -resultBundlePath build/HarborTests.xcresult \
      ${only_testing_args[@]+"${only_testing_args[@]}"} \
      test \
      CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" 2>&1 | tee build/HarborTests.log; then
      status=1
    fi

    # Collect sanitized Harbor playback engine logs from the simulator if available.
    SIM_UDID="$IPHONE_SIMULATOR_UDID"
    if [ -n "$SIM_UDID" ]; then
      xcrun simctl spawn "$SIM_UDID" log show --style compact --last 30m \
        --predicate 'subsystem == "site.harbor.ios"' 2>/dev/null \
        | sed -E 's/(token|auth|key|sig|Authorization|authKey)=[^&[:space:]]+/\1=[REDACTED]/Ig; s/Bearer [^[:space:]]+/Bearer [REDACTED]/Ig' \
        > build/playback-engine.log || true
    fi
    grep -E 'HarborPlaybackTest:|MobileVLCKit|playback' build/HarborTests.log \
      | sed -E 's/(token|auth|key|sig|Authorization|authKey)=[^&[:space:]]+/\1=[REDACTED]/Ig; s/Bearer [^[:space:]]+/Bearer [REDACTED]/Ig' \
      >> build/playback-engine.log || true

    if [ "$status" -ne 0 ]; then
      while IFS= read -r issue; do
        echo "::error::${issue//%/%25}"
      done < <(grep -E 'error:|failed \(' build/HarborTests.log | head -30 || true)
      exit "$status"
    fi
    ;;

  test-ipad)
    IPAD_UDID="$IPAD_SIMULATOR_UDID"
    if [ -z "${IPAD_UDID}" ]; then
      echo "No available iPad simulator was found"
      exit 1
    fi
    xcodebuild -derivedDataPath "$HOME/Library/Developer/Xcode/DerivedData/HarborCI" -workspace Harbor.xcworkspace \
      -scheme Harbor \
      -configuration Debug \
      -destination "platform=iOS Simulator,id=${IPAD_UDID}" \
      -resultBundlePath build/HarborIPadTests.xcresult \
      -only-testing:HarborUITests/LaunchSmokeTests/testSignedInDesignNavigationShowsPrimaryScreens \
      test \
      CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""
    ;;

  test-legacy)
    legacy="$(xcrun simctl list devices available -j | python3 -c '
import json,sys
devices = json.load(sys.stdin)["devices"]
legacy = [(int(key.split("iOS-")[-1].split("-")[0]), device["udid"])
          for key, entries in devices.items() if ".iOS-" in key
          for device in entries if device["name"].startswith("iPhone")
          and 16 <= int(key.split("iOS-")[-1].split("-")[0]) < 26]
print(max(legacy)[1] if legacy else "")
')"
    if [ -z "$legacy" ]; then
      echo "No compatible pre-iOS 26 iPhone simulator installed"
    else
      xcodebuild -derivedDataPath "$HOME/Library/Developer/Xcode/DerivedData/HarborCI" -workspace Harbor.xcworkspace -scheme Harbor -configuration Debug \
        -destination "platform=iOS Simulator,id=$legacy" \
        -resultBundlePath build/HarborLegacyTests.xcresult \
        -only-testing:HarborUITests/ExperienceGalleryTests/testLegacyNavigationGallery \
        test CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""
    fi
    ;;

  export-screenshots)
    if [ -d build/HarborTests.xcresult ]; then
      mkdir -p build/design-screenshots build/playback-screenshots
      xcrun xcresulttool export attachments \
        --path build/HarborTests.xcresult \
        --output-path build/design-screenshots
      python3 -c '
import json, os, shutil
root = "build/design-screenshots"
dest = "build/playback-screenshots"
manifest = os.path.join(root, "manifest.json")
if os.path.exists(manifest):
    with open(manifest) as f:
        entries = json.load(f)
    for item in entries:
        for att in item.get("attachments", []):
            human = att.get("suggestedHumanReadableName", "")
            exported = att.get("exportedFileName", "")
            src = os.path.join(root, exported)
            if human.startswith("Playback-") and os.path.isfile(src):
                shutil.copy2(src, os.path.join(dest, exported))
'
    fi

    if [ -d build/HarborLegacyTests.xcresult ]; then
      mkdir -p build/design-screenshots/legacy
      xcrun xcresulttool export attachments \
        --path build/HarborLegacyTests.xcresult \
        --output-path build/design-screenshots/legacy
    fi
    ;;

  archive)
    xcodebuild -derivedDataPath "$HOME/Library/Developer/Xcode/DerivedData/HarborCI" -workspace Harbor.xcworkspace \
      -scheme Harbor \
      -configuration Release \
      -destination 'generic/platform=iOS' \
      -archivePath build/Harbor.xcarchive \
      archive \
      ARCHS=arm64 CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""
    ;;

  package)
    APP="build/Harbor.xcarchive/Products/Applications/Harbor.app"
    test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")" = "site.harbor.ios"
    test "$(/usr/libexec/PlistBuddy -c 'Print :MinimumOSVersion' "$APP/Info.plist")" = "16.0"
    executable="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP/Info.plist")"
    archs="$(xcrun lipo -archs "$APP/$executable")"
    if [[ "$archs" != arm64 ]]; then
      echo "::error::Expected arm64 iPhone executable, found $archs"
      exit 1
    fi
    echo "IPA executable architecture: $archs"
    test -s "$APP/P2PNotices.txt"
    xcrun otool -L "$APP/$executable" > build/linked-libraries.txt
    if grep -E 'lib(torrent|crypto|ssl|HarborP2P).*dylib' build/linked-libraries.txt; then
      echo "::error::Expected static native dependencies"; exit 1
    fi
    LC_ALL=C grep -aq 'HarborP2P/2.0.16' "$APP/$executable"
    for language in ar en; do
      test -s "$APP/$language.lproj/Localizable.strings"
      plutil -lint "$APP/$language.lproj/Localizable.strings"
    done
    mkdir -p build/Payload
    cp -R "build/Harbor.xcarchive/Products/Applications/Harbor.app" build/Payload/
    cd build
    zip -qry Harbor-unsigned.ipa Payload
    unzip -tq Harbor-unsigned.ipa
    unzip -Z1 Harbor-unsigned.ipa > ipa-contents.txt
    grep -Fxq "Payload/Harbor.app/P2PNotices.txt" ipa-contents.txt
    grep -Fxq "Payload/Harbor.app/$executable" ipa-contents.txt
    ;;

  size-report)
    bash scripts/app-size-report.sh \
      "build/Harbor.xcarchive/Products/Applications/Harbor.app" \
      "build/Harbor-unsigned.ipa"
    ;;

  *)
    echo "Unknown iOS CI step: ${1:-<missing>}" >&2
    exit 2
    ;;
esac
