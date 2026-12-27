#!/bin/bash
# Offline orchestration tests. Both executables are stubs; no socket is opened.
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
base=$(cd "${TMPDIR:-/tmp}" && pwd -P)
work=$(mktemp -d "$base/Recess-script-test.XXXXXX")
cleanup() {
    if [[ $(cd "$work" && pwd -P) == "$base"/Recess-script-test.?????? ]]; then
        rm -r -- "$work"
    fi
}
trap cleanup EXIT
cat >"$work/xcrun" <<'STUB'
#!/bin/bash
[[ $* == '--find simctl' && ${missing_simctl-} != 1 ]]
STUB
cat >"$work/xcodebuild" <<'STUB'
#!/bin/bash
printf '%s\n' "$*" >>"$TMPDIR/calls"
if [[ $* == *RECESS_FIXTURE* ]]; then exit "$fixture_status"; fi
case $ordinary_result in
    pass) echo '** TEST SUCCEEDED **' ;;
    build) echo '** BUILD FAILED **'; exit 65 ;;
    interrupt) exit 130 ;;
    fail)
        echo "Test Case '-[RecessUITests.RecessUITests testConsentCancellationAndTwoFieldManualCard]' failed (37.161 seconds)."
        echo '** TEST FAILED **'
        exit 65 ;;
esac
STUB
cat >"$work/node" <<'STUB'
#!/bin/bash
[[ $* == 'server/fixture.mjs --delays' ]] || exit 2
for ms in $delays; do echo "[fixture] delayMs=$ms"; done
for review in $reviews; do echo "[fixture] review=$review"; done
echo 'http://127.0.0.1:18787/v1/rest'
exec sleep 20
STUB
chmod +x "$work/xcodebuild" "$work/node" "$work/xcrun"
export PATH="$work:$PATH"
[[ $(command -v node) == "$work/node" && $(command -v xcodebuild) == "$work/xcodebuild" ]]

run_case() {
    local name=$1 expected=$2 summary=$3 status=0
    export TMPDIR="$work/$name" ordinary_result="$4" fixture_status="$5" delays="$6"
    shift 6
    mkdir "$TMPDIR"
    bash server/test-demo.sh "$@" >"$TMPDIR/run.log" 2>&1 || status=$?
    if [[ $status != "$expected" ]]; then cat "$TMPDIR/run.log" >&2; exit 1; fi
    grep -Fxq "$summary" "$TMPDIR"/Recess-demo.*/stages.txt
    [[ -s "$TMPDIR"/run.log ]]
    if [[ $summary == *skipped ]]; then
        [[ $(wc -l <"$TMPDIR/calls") -eq 1 ]]
    else
        [[ $(wc -l <"$TMPDIR/calls") -eq 2 ]]
        grep -q '本机测试记录' "$TMPDIR"/Recess-demo.*/fallback.log
        grep -q '127.0.0.1:18787' "$TMPDIR"/Recess-fallback.*/fixture.log
        grep -q 'RECESS_FIXTURE.*testFixtureSlowInitialFallback.*testFixtureSlowCorrectionKeepsManualCard' "$TMPDIR/calls"
        grep -q 'testFixtureRejectedQuietCorrectionKeepsVerifiedCard.*testFixtureInvalidFirstPlanRetainsOnlyOriginal' "$TMPDIR/calls"
    fi
    echo "ok $name  $summary"
}

four='5000 2800 0 8000'
export reviews='v06-initial v06-correction s15-invalid'
mkdir "$work/preflight"
if TMPDIR="$work/preflight" missing_simctl=1 bash server/test-demo.sh --focused >"$work/preflight.log" 2>&1; then exit 1; fi
grep -q 'DEVELOPER_DIR' "$work/preflight.log"
[[ ! -e "$work/preflight/calls" ]]
echo 'ok missing_simctl'
run_case default 0 'ordinary=0 fallback=0' pass 0 "$four"
grep -q 'testDebugTraceIsVisibleBeforeClosingAfterConsecutiveRequestsAndRelaunch' "$TMPDIR/calls"
grep -q 'testWalkingRefusalOverridesPermission' "$TMPDIR/calls"
grep -q 'RecessTests/TongjiKeyTests' "$TMPDIR/calls"
grep -q 'RecessTests/TongjiAssistantTests' "$TMPDIR/calls"
grep -q 'RecessTests/LocalFallbackTests' "$TMPDIR/calls"
grep -q 'testCustomMinuteInputAcceptsOnlyWholeMinutesInRange' "$TMPDIR/calls"
grep -q 'testOnlinePlannedCompletionRequiresNextAction' "$TMPDIR/calls"
grep -q 'testColdLaunchKeepsTheTimerAndCardIfFeedbackOrHistoryIsDamaged' "$TMPDIR/calls"
grep -q 'testFailedResultEditsPreserveTheOriginalAndAllowRetry' "$TMPDIR/calls"
grep -q 'testClockRollbackCannotRestartAnEarlyFinishOrBlockANewExtension' "$TMPDIR/calls"
grep -q 'testOversizedCorrectionStaysEditableAndNeverUsesAnOldDurationSilently' "$TMPDIR/calls"
if grep -q 'RECESS_REQUIRE_SOFTWARE_KEYBOARD' "$TMPDIR/calls"; then exit 1; fi
grep -q 'testOutOfRangeOrFractionalTimeCannotReuseTheDefault' "$TMPDIR/calls"
grep -q 'testCancelledConsentKeepsBothManualFieldsOfflineUntilResume' "$TMPDIR/calls"
grep -q 'RecessUITests/RecessUITests ' "$TMPDIR/calls"
run_case focused 65 'ordinary=65 fallback=0' fail 0 "$four" --focused
ordinary=$(head -n 1 "$TMPDIR/calls")
[[ $ordinary == *'SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG RECESS_REQUIRE_SOFTWARE_KEYBOARD'* ]]
[[ $(tail -n 1 "$TMPDIR/calls") != *RECESS_REQUIRE_SOFTWARE_KEYBOARD* ]]
[[ $(printf '%s\n' "$ordinary" | grep -o -- '-only-testing:' | wc -l) -eq 11 ]]
[[ $ordinary == *testOutOfRangeOrFractionalTimeCannotReuseTheDefault* ]]
[[ $ordinary == *testCancelledConsentKeepsBothManualFieldsOfflineUntilResume* ]]
[[ $ordinary == *testConsentCancellationAndTwoFieldManualCard* ]]
[[ $ordinary == *testManualReturnCardShowsNextActionAndPreservesOriginalNote* ]]
[[ $ordinary == *testLocalPreviewBuildsThreeStepsAndQuietCorrectionKeepsStudyCard* ]]
[[ $ordinary == *testVerifiedCardSurvivesRejectedOrFailedCorrectionThroughRelaunch* ]]
[[ $ordinary == *testVerifiedCardSurvivesLocalChoiceSkipTimeoutAndDirectStartDuringCorrection* ]]
[[ $ordinary == *testVerifiedCardFollowsLocalPlanUntilNotePurposeChanges* ]]
[[ $ordinary == *testVerifiedCardCannotReturnAfterDeletingOrReplacingNoteDuringCorrection* ]]
[[ $ordinary == *testQuietCorrectionRequiresAnExplicitSoundVetoAndPreservesBothFields* ]]
[[ $ordinary == *testSeatedFifteenMinuteCombinationKeepsTheReportCardAndRejectsInvalidCandidates* ]]
run_case build 65 'ordinary=65 fallback=skipped' build 0 "$four"
run_case interrupt 130 'ordinary=130 fallback=skipped' interrupt 0 "$four"
run_case fixture 65 'ordinary=0 fallback=65' pass 65 "$four"
run_case both 65 'ordinary=65 fallback=70' fail 70 '5000'
run_case missing 1 'ordinary=0 fallback=1' pass 0 '5000 2800 0'
run_case duplicate 1 'ordinary=0 fallback=1' pass 0 '5000 2800 0 0'
run_case extra 1 'ordinary=0 fallback=1' pass 0 "$four 123"
reviews='v06-initial v06-correction' run_case missing_review 1 'ordinary=0 fallback=1' pass 0 "$four"
reviews='v06-initial v06-initial s15-invalid' run_case duplicate_review 1 'ordinary=0 fallback=1' pass 0 "$four"
