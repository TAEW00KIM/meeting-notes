#!/bin/zsh
# 시험을 모두 돌린다. 가짜 서버와 가짜 소리만 쓰고, 마이크, 키체인, 저장된 회의는 건드리지 않는다.
# Runs all tests with fake servers and generated sound. The microphone, keychain and saved meetings are left alone.
cd "${0:A:h}/.." || exit 1
setopt pipefail
app=$(tools/build.sh Debug | tail -1) || exit 1
echo "== NotetakerKit"; (cd NotetakerKit && swift test 2>&1 | grep -E ": error:|recorded an issue|Test run with") || exit 1
echo "== 맥 앱 / Mac app"
xcodebuild -scmProvider system -project Notetaker.xcodeproj -scheme Notetaker -destination platform=macOS,arch=arm64 -derivedDataPath build.noindex test 2>&1 | grep -E "error:|recorded an issue|Test run with|TEST (SUCCEEDED|FAILED)" || exit 1
echo "== MCP"; NOTETAKER_MCP=$app/Contents/MacOS/Notetaker python3 tools/mcp/test_server.py
