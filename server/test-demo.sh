#!/bin/bash
# No credentials or provider calls. Run the ordinary UI before the local fixture.
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
unset TONGJI_API_KEY DEEPSEEK_API_KEY
if (( $# > 1 )) || [[ $# == 1 && ${1-} != --focused ]]; then
    echo '用法：bash server/test-demo.sh [--focused]' >&2
    exit 2
fi
command -v xcodebuild >/dev/null || { echo '需要装有 Xcode 的 Mac。' >&2; exit 1; }
command -v node >/dev/null || { echo '回环测试需要 Node.js 22+。' >&2; exit 1; }
xcrun --find simctl >/dev/null || {
    echo '找不到 simctl。请在当前终端将 DEVELOPER_DIR 指向 Xcode.app/Contents/Developer 后重试。' >&2
    exit 1
}

tests=(
    -only-testing:RecessTests/DeepSeekFlowTests/testOutOfRangeOrFractionalTimeCannotReuseTheDefault
    -only-testing:RecessTests/DeepSeekFlowTests/testCancelledConsentKeepsBothManualFieldsOfflineUntilResume
    -only-testing:RecessTests/DeepSeekFlowTests/testVerifiedCardSurvivesRejectedOrFailedCorrectionThroughRelaunch
    -only-testing:RecessTests/DeepSeekFlowTests/testVerifiedCardSurvivesLocalChoiceSkipTimeoutAndDirectStartDuringCorrection
    -only-testing:RecessTests/DeepSeekFlowTests/testVerifiedCardFollowsLocalPlanUntilNotePurposeChanges
    -only-testing:RecessTests/DeepSeekFlowTests/testVerifiedCardCannotReturnAfterDeletingOrReplacingNoteDuringCorrection
    -only-testing:RecessTests/RelayTransportTests/testQuietCorrectionRequiresAnExplicitSoundVetoAndPreservesBothFields
    -only-testing:RecessTests/RelayTransportTests/testSeatedFifteenMinuteCombinationKeepsTheReportCardAndRejectsInvalidCandidates
)
if [[ ${1-} == --focused ]]; then
    echo '定向验收需要软件键盘。请先在 Simulator 中断开硬件键盘映射。'
    tests+=(
        'SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG RECESS_REQUIRE_SOFTWARE_KEYBOARD'
        -only-testing:RecessUITests/RecessUITests/testConsentCancellationAndTwoFieldManualCard
        -only-testing:RecessUITests/RecessUITests/testManualReturnCardShowsNextActionAndPreservesOriginalNote
        -only-testing:RecessUITests/RecessUITests/testLocalPreviewBuildsThreeStepsAndQuietCorrectionKeepsStudyCard
    )
else
    tests+=(
        -only-testing:RecessUITests/RecessUITests
        -only-testing:RecessTests/TongjiKeyTests
        -only-testing:RecessTests/TongjiAssistantTests
        -only-testing:RecessTests/LocalFallbackTests
        -only-testing:RecessTests/RestDraftTests/testCustomMinuteInputAcceptsOnlyWholeMinutesInRange
        -only-testing:RecessTests/DeepSeekFlowTests/testLateReplyCannotUndoLocalActionsOrTimeout
        -only-testing:RecessTests/DeepSeekFlowTests/testDirectFailureKeepsTheWaitingPlanEvenWhenSkipAndTimeoutOverlap
        -only-testing:RecessTests/DeepSeekFlowTests/testFallbackVisibilityIsRecordedOnceAfterDismissalAndNeverForAnOldRequest
        -only-testing:RecessTests/DeepSeekFlowTests/testDebugTraceIsVisibleBeforeClosingAfterConsecutiveRequestsAndRelaunch
        -only-testing:RecessTests/RoutineTests
        -only-testing:RecessTests/FeedbackHistoryTests
        -only-testing:RecessTests/VoiceInputTests
        -only-testing:RecessTests/AudioRoutePolicyTests
        -only-testing:RecessTests/PreviewAssistantTests/testWalkingRefusalOverridesPermission
        -only-testing:RecessTests/PreviewAssistantTests/testDistantViewRefusalIsHonoredInNotesAndCorrections
        -only-testing:RecessTests/PreviewAssistantTests/testPlannedCompletionIsNotRecordedAsProgress
        -only-testing:RecessTests/ValidationRegressionTests/testOnlineCorrectionsEnforceWalkingAndViewRefusals
        -only-testing:RecessTests/ValidationRegressionTests/testOnlinePlannedCompletionRequiresNextAction
        -only-testing:RecessTests/RestSessionTests/testDamagedOptionalFieldsPreserveTheRestAndOriginalNote
        -only-testing:RecessTests/RestViewModelTests/testColdLaunchKeepsTheTimerAndCardIfFeedbackOrHistoryIsDamaged
        -only-testing:RecessTests/RestViewModelTests/testFailedResultEditsPreserveTheOriginalAndAllowRetry
        -only-testing:RecessTests/RestViewModelTests/testClockRollbackCannotRestartAnEarlyFinishOrBlockANewExtension
        -only-testing:RecessTests/DeepSeekFlowTests/testOversizedCorrectionStaysEditableAndNeverUsesAnOldDurationSilently
        -only-testing:RecessTests/DeepSeekFlowTests/testPartialAIChoiceKeepsBothVerifiedNeedsWithoutLosingCardOrOverridingVeto
        -only-testing:RecessTests/DeepSeekFlowTests/testDefaultCanBePrefilledButExplicitFiveAndCancellationAreRespected
        -only-testing:RecessTests/DeepSeekFlowTests/testTwoMinuteCorrectionCanStartLocallyWithoutSendingIt
        -only-testing:RecessTests/DeepSeekFlowTests/testUnmappedFeelingsStayLocalOnInitialAndCorrectedRequests
        -only-testing:RecessTests/DeepSeekFlowTests/testAllDurationsUseOneConsentAndExactTimeIncludingShortenedCorrections
        -only-testing:RecessTests/DeepSeekFlowTests/testVerifiedAIAllocationSurvivesRestoreAndLocalEditsInvalidateIt
        -only-testing:RecessTests/DeepSeekFlowTests/testInvalidScheduleOrFailureKeepsCorrectedMinutesAndManualCard
        -only-testing:RecessTests/RelayTransportTests/testRelayExampleUsesVerifiedSplitAndPreservesStudyCard
        -only-testing:RecessTests/RelayTransportTests/testWireScheduleUsesWholeMinutesAndCannotSmuggleFieldsOrLongActivities
        -only-testing:RecessTests/SuggestionReviewTests/testSchedulesCannotBypassActivityRestrictionsOrAddUnsupportedEyeRest
    )
fi

out=$(mktemp -d "${TMPDIR:-/tmp}/Recess-demo.XXXXXX")
printf '普通 Debug 测试记录 %s\n' "$out"
ordinary=0
xcodebuild -project app/Recess.xcodeproj -scheme Recess -configuration Debug \
    -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=latest' \
    -parallel-testing-enabled NO -resultBundlePath "$out/Demo.xcresult" \
    "${tests[@]}" test 2>&1 | tee "$out/ordinary.log" || ordinary=$?

# Xcode returns 65 for both failed test cases and build failures. Only a
# completed XCTest failure allows the independent loopback run to proceed.
if (( ordinary != 0 )); then
    if (( ordinary >= 128 )) || ! grep -Eq '^Test Case .+ failed ' "$out/ordinary.log" ||
            ! grep -Fq '** TEST FAILED **' "$out/ordinary.log"; then
        echo '普通阶段未正常完成，跳过回环。请查看 ordinary.log。' >&2
        printf 'ordinary=%d fallback=skipped\n' "$ordinary" | tee "$out/stages.txt"
        exit "$ordinary"
    fi
    echo '普通阶段有失败用例，详见 ordinary.log。继续独立检查回环，不重跑普通用例。' >&2
fi

fallback=0
bash server/test-fallback.sh 2>&1 | tee "$out/fallback.log" || fallback=$?
printf 'ordinary=%d fallback=%d\n' "$ordinary" "$fallback" | tee "$out/stages.txt"
if (( fallback != 0 )); then
    echo '回环阶段失败，请检查 fallback.log 和本机测试目录中的 fixture.log。' >&2
fi
printf '验收结束。演示前在 Xcode 选择普通 Debug、iPhone 16 Pro，按 ⌘R 运行。\n'
if (( ordinary != 0 )); then exit "$ordinary"; fi
exit "$fallback"
