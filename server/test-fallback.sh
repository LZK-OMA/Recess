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

status=0
xcodebuild -project app/Recess.xcodeproj -scheme Recess -configuration Debug \
    -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=latest' \
    'SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG RECESS_FIXTURE' \
    -parallel-testing-enabled NO -resultBundlePath "$out/Fallback.xcresult" \
    -only-testing:RecessUITests/RecessUITests/testFixtureSlowInitialFallback \
    -only-testing:RecessUITests/RecessUITests/testFixtureSlowCorrectionKeepsManualCard test || status=$?

# Report missing/duplicate requests even when a UI assertion failed earlier.
# Preserve the xcodebuild status if both the tests and the counts failed.
if (( status != 0 )); then
    printf '回环 xcodebuild 退出码 %d。\n' "$status" >&2
fi
count=$(grep -c '^\[fixture\] delayMs=' "$out/fixture.log" || true)
if [[ $count != 4 ]]; then
    printf '应恰好收到四个本机模拟请求，实收 %s 个。\n' "$count" >&2
    if (( status == 0 )); then status=1; fi
fi
for ms in 5000 2800 0 8000; do
    if [[ $(grep -Fxc "[fixture] delayMs=$ms" "$out/fixture.log") != 1 ]]; then
        echo "延迟 $ms ms 的模拟请求应恰好出现一次，请检查测试记录。" >&2
        if (( status == 0 )); then status=1; fi
    fi
done
exit "$status"
