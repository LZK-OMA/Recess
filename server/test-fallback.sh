#!/bin/bash
# Mac only. Keep the mock and the two focused UI tests on the same revision.
set -eu
cd -- "$(dirname -- "$0")/.."
unset TONGJI_API_KEY DEEPSEEK_API_KEY
command -v xcodebuild >/dev/null || { echo '请在装有 Xcode 的 Mac 上运行。' >&2; exit 1; }

out=$(mktemp -d "${TMPDIR:-/tmp}/Recess-fallback.XXXXXX")
printf '本机测试记录 %s\n' "$out"
node server/fixture.mjs --delays >"$out/fixture.log" 2>&1 &
fixture=$!
stop_fixture() {
    kill "$fixture" 2>/dev/null || true
    wait "$fixture" 2>/dev/null || true
    cat "$out/fixture.log"
}
trap stop_fixture EXIT
for attempt in {1..50}; do
    grep -q '127.0.0.1:18787/v1/rest' "$out/fixture.log" && break
    kill -0 "$fixture" 2>/dev/null || break
    sleep 0.1
done
if ! grep -q '127.0.0.1:18787/v1/rest' "$out/fixture.log"; then
    exit 1
fi

xcodebuild -project app/Recess.xcodeproj -scheme Recess -configuration Debug \
    -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=latest' \
    'SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG RECESS_FIXTURE' \
    -parallel-testing-enabled NO -resultBundlePath "$out/Fallback.xcresult" \
    -only-testing:RecessUITests/RecessUITests/testFixtureSlowInitialFallback \
    -only-testing:RecessUITests/RecessUITests/testFixtureSlowCorrectionKeepsManualCard test

# Reject a green build that skipped a test or silently repeated a request.
if [[ $(grep -c '^\[fixture\] delayMs=' "$out/fixture.log") != 4 ]]; then
    echo "应恰好收到四个本机模拟请求。" >&2
    exit 1
fi
for ms in 5000 2800 0 8000; do
    if [[ $(grep -Fxc "[fixture] delayMs=$ms" "$out/fixture.log") != 1 ]]; then
        echo "延迟 $ms ms 的模拟请求应恰好出现一次，请检查测试记录。" >&2
        exit 1
    fi
done
