#!/bin/zsh
# 맥 앱을 빌드한다. / Builds the Mac app.
#   tools/build.sh [Release|Debug]    -> build.noindex/Build/Products/<구성>/Notetaker.app
cd "${0:A:h}/.." || exit 1
command -v xcodegen >/dev/null || { echo "XcodeGen이 필요합니다. / XcodeGen is required: brew install xcodegen"; exit 1 }
config=${1:-Release}
xcodegen generate -q || exit 1
xcodebuild -scmProvider system -project Notetaker.xcodeproj -scheme Notetaker -configuration $config -derivedDataPath build.noindex -quiet build || exit 1
echo "$PWD/build.noindex/Build/Products/$config/Notetaker.app"
