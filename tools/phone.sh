#!/bin/zsh
# 아이폰 앱을 시뮬레이터에서 시험한다. / Tests the iPhone app in a simulator.
#   tools/phone.sh "iPhone 17"
cd "${0:A:h}/.." || exit 1
setopt pipefail
command -v xcodegen >/dev/null || { echo "XcodeGen이 필요합니다. / XcodeGen is required: brew install xcodegen"; exit 1 }
[[ -n $1 ]] || { echo "시뮬레이터 이름을 적어 주세요. / Give a simulator name:"; xcrun simctl list devices available | grep iPhone; exit 1 }
xcodegen generate -q || exit 1
xcodebuild -scmProvider system -project Notetaker.xcodeproj -scheme NotetakerPhone -destination "platform=iOS Simulator,name=$1" -derivedDataPath build.noindex/phone test 2>&1 \
  | grep -E "error:|recorded an issue|Test run with|TEST (SUCCEEDED|FAILED)"
