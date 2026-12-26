#!/bin/bash
# No credentials or provider calls. Run the ordinary UI before the local fixture.
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
unset TONGJI_API_KEY DEEPSEEK_API_KEY
command -v xcodebuild >/dev/null || { echo '需要装有 Xcode 的 Mac。' >&2; exit 1; }
command -v node >/dev/null || { echo '回环测试需要 Node.js 22+。' >&2; exit 1; }

out=$(mktemp -d "${TMPDIR:-/tmp}/Recess-demo.XXXXXX")
printf '普通 Debug 测试记录 %s\n' "$out"
xcodebuild -project app/Recess.xcodeproj -scheme Recess -configuration Debug \
    -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=latest' \
    -parallel-testing-enabled NO -resultBundlePath "$out/Demo.xcresult" \
    -only-testing:RecessUITests/RecessUITests \
    -only-testing:RecessTests/DeepSeekFlowTests/testDefaultCanBePrefilledButExplicitFiveAndCancellationAreRespected \
    -only-testing:RecessTests/DeepSeekFlowTests/testTwoMinuteCorrectionCanStartLocallyWithoutSendingIt \
    -only-testing:RecessTests/DeepSeekFlowTests/testUnmappedFeelingsStayLocalOnInitialAndCorrectedRequests \
    test 2>&1 | tee "$out/ordinary.log"

bash server/test-fallback.sh 2>&1 | tee "$out/fallback.log"
printf '验收结束。演示前在 Xcode 选择普通 Debug、iPhone 16 Pro，按 ⌘R 运行。\n'
