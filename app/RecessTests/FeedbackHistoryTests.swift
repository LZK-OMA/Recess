import Foundation
import XCTest
@testable import Recess

final class FeedbackHistoryTests: XCTestCase {
    private let library = RestDraft(minutes: 3, scene: .library, need: .tired)

    private func session(_ draft: RestDraft, _ plan: RestPlan, _ feedback: Energy?) throws -> RestSession {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        var result = try XCTUnwrap(RestSession(draft: draft, plan: plan, now: start))
        result.feedback = feedback
        return result
    }

    func testOnlyCompleteContextsWithFeedbackAreSaved() throws {
        var history = FeedbackHistory()
        history.record(try session(library, .quiet, nil))
        history.record(try session(RestDraft(minutes: 3, scene: .library), .quiet, .better))
        history.record(try session(RestDraft(minutes: 3, need: .tired), .quiet, .better))
        XCTAssertEqual(history.count, 0)
        XCTAssertNil(history.preferred(for: library))
    }

    func testMatchingRequiresAllThreeInputsAndOfflineNotesNeverUseHistory() throws {
        var history = FeedbackHistory()
        history.record(try session(library, .quiet, .worse))
        history.record(try session(library, .view, .better))
        XCTAssertEqual(history.preferred(for: library), .view)

        var draft = library
        draft.minutes = 5
        XCTAssertNil(history.preferred(for: draft))
        draft = library
        draft.scene = .dorm
        XCTAssertNil(history.preferred(for: draft))
        draft = library
        draft.need = .stiff
        XCTAssertNil(history.preferred(for: draft))
        draft = library
        draft.note = "电脑没人看。"
        history.record(try session(library, .quiet, .better))
        XCTAssertNil(history.preferred(for: draft))
    }

    func testSinglePlanRatingsWithMixedNeedsCannotEnterSingleNeedHistory() throws {
        var history = FeedbackHistory()
        var mixed = library
        mixed.setFeelings([.tired])
        mixed.verifiedStiffness = true
        var both = RestDraft(minutes: 5, scene: .library, need: .stiff)
        both.verifiedStiffness = true
        both.verifiedEyes = true
        for draft in [mixed, both] {
            let saved = try session(draft, .quiet, .better)
            XCTAssertFalse(saved.routine.isCombination)
            let data = try JSONEncoder().encode(saved)
            history.record(try JSONDecoder().decode(RestSession.self, from: data))
        }
        XCTAssertEqual(history.count, 0)

        // The same need selected and mentioned in the note is still just one need.
        var exact = both
        exact.verifiedEyes = false
        exact.setFeelings([.stiff])
        history.record(try session(exact, .quiet, .better))
        history.record(try session(library, .view, .better))
        XCTAssertEqual(history.count, 2)
        XCTAssertEqual(history.preferred(for: exact), .quiet)
        XCTAssertNil(history.preferred(for: both))
        XCTAssertNil(history.preferred(for: mixed))
    }

    func testSingleActivityRatingCannotRankACombinationWithTheSameFirstStep() throws {
        var current = RestDraft(minutes: 5, scene: .library, need: .tired)
        var history = FeedbackHistory()
        history.record(try session(current, .quiet, .better))
        history.record(try session(current, .view, .better))
        XCTAssertEqual(history.preferred(for: current), .view)
        try current.acceptSchedule(RestRoutine(steps: [
            RestStep(plan: .view, seconds: 120), RestStep(plan: .quiet, seconds: 180)
        ]))
        XCTAssertEqual(history.preferred(for: current), .quiet)
        current.resetSchedule()
        XCTAssertEqual(history.preferred(for: current), .view)
    }

    func testMostRecentHelpfulFeasibleChoiceWins() throws {
        var history = FeedbackHistory()
        var walking = library
        walking.canLeave = true
        walking.wantsWalk = true
        history.record(try session(library, .view, .better))
        history.record(try session(walking, .walk, .better))
        history.record(try session(library, .timer, .better))
        XCTAssertEqual(history.preferred(for: walking), .walk)
        XCTAssertEqual(history.preferred(for: library), .view)
    }

    func testHistoryCannotOverrideAudioOptInOrEnableAudio() throws {
        var history = FeedbackHistory()
        var guided = library
        guided.wantsGuide = true
        history.record(try session(library, .view, .better))
        XCTAssertNil(history.preferred(for: guided))
        history.record(try session(guided, .guide, .better))
        XCTAssertEqual(history.preferred(for: library), .view)
    }

    func testLimitAppliesPerContextAndNewFeedbackSupersedesEarlierRating() throws {
        var history = FeedbackHistory()
        var dorm = library
        dorm.scene = .dorm
        history.record(try session(library, .view, .better))
        history.record(try session(dorm, .quiet, .better))
        history.record(try session(library, .quiet, .better))
        history.record(try session(library, .quiet, .worse))
        XCTAssertEqual(history.preferred(for: library), .view)
        history.record(try session(library, .timer, .same))
        XCTAssertEqual(history.count, 4)
        XCTAssertNil(history.preferred(for: library))
        XCTAssertEqual(history.preferred(for: dorm), .quiet)
    }

    func testRoundTripRetainsExtensionWithoutStoringNotesOrDates() throws {
        var history = FeedbackHistory()
        var rest = try session(library, .quiet, .better)
        rest.extend(at: rest.endAt)
        rest.note = "PRIVATE-NOTE"
        history.record(rest)

        let data = try JSONEncoder().encode(history)
        let encoded = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(encoded.contains("PRIVATE-NOTE"))
        XCTAssertFalse(encoded.contains("endAt"))
        XCTAssertTrue(encoded.contains("\"extended\":true"))
        let decoded = try JSONDecoder().decode(FeedbackHistory.self, from: data)
        XCTAssertEqual(decoded, history)
        XCTAssertEqual(decoded.preferred(for: library), .quiet)
        XCTAssertNil(FeedbackHistory().preferred(for: library))
    }

    func testLegacySingleRatingsMigrateInOrderAndRetainTheirOwnThreeSlots() throws {
        let json = """
        {"history":{"groups":[{"scene":"library","need":"stiff","minutes":5},[
          {"plan":"quiet","feedback":"same","extended":false},
          {"plan":"view","feedback":"better","extended":true},
          {"plan":"quiet","feedback":"better","extended":false}
        ]]}}
        """
        let migrated = try JSONDecoder().decode(RestArchive.self, from: Data(json.utf8))
        var history = try XCTUnwrap(migrated.history)
        let draft = RestDraft(minutes: 5, scene: .library, need: .stiff)
        XCTAssertEqual(history.count, 3)
        XCTAssertEqual(history.combinationCount, 0)
        XCTAssertEqual(history.preferred(for: draft), .view)
        for energy in [Energy.better, .same, .worse, .better] {
            history.record(try session(draft, .ease, energy))
        }
        XCTAssertEqual(history.count, 3)
        XCTAssertEqual(history.combinationCount, 3)
        XCTAssertEqual(history.preferredRoutine(for: draft), .shoulders)
        history.record(try session(draft, .ease, .same))
        XCTAssertEqual(history.preferred(for: draft), .view)
        history.record(try session(draft, .quiet, .better))
        XCTAssertEqual(history.preferred(for: draft), .quiet)
        history.record(try session(draft, .ease, .better))
        XCTAssertEqual(history.preferredRoutine(for: draft), .shoulders)
        let encoded = try JSONEncoder().encode(history)
        XCTAssertEqual(try JSONDecoder().decode(FeedbackHistory.self, from: encoded), history)
    }

    func testExactRoutineIncludesSecondsAndUsesLatestRatingOfEachSplit() throws {
        var history = FeedbackHistory()
        var draft = RestDraft(minutes: 5, scene: .library)
        draft.setFeelings([.eyes, .stiff])
        let differentSplit = RestRoutine(steps: [
            RestStep(plan: .ease, seconds: 120), RestStep(plan: .view, seconds: 60),
            RestStep(plan: .quiet, seconds: 120)
        ])
        history.record(try session(draft, .ease, .better))
        try draft.acceptSchedule(differentSplit)
        history.record(try session(draft, .ease, .better))
        XCTAssertEqual(history.preferredRoutine(for: draft), differentSplit)
        history.record(try session(draft, .ease, .worse))
        XCTAssertEqual(history.preferredRoutine(for: draft), .shouldersAndEyes)
        draft.resetSchedule()
        history.record(try session(draft, .ease, .same))
        XCTAssertNil(history.preferredRoutine(for: draft))
        XCTAssertEqual(history.combinationCount, 3)
        XCTAssertEqual(history.count, 0)
    }

    func testBrokenHistoricalStepCannotWipeTheActiveSessionOrOtherRatings() throws {
        var history = FeedbackHistory()
        history.record(try session(library, .view, .better))
        let long = RestDraft(minutes: 15, scene: .library, need: .stiff)
        history.record(try session(long, .ease, .better))
        var active = try session(library, .quiet, nil)
        active.note = "回来核对表格"
        active.card = ReturnCard(nextAction: "核对表格")
        let encoded = try JSONEncoder().encode(RestArchive(session: active, history: history))
        let json = String(decoding: encoded, as: UTF8.self)
        for broken in [json.replacingOccurrences(of: "\"ease\"", with: "\"unknown\""),
                       json.replacingOccurrences(of: "\"seconds\":120", with: "\"seconds\":-1")] {
            XCTAssertNotEqual(broken, json)
            let archive = try JSONDecoder().decode(RestArchive.self, from: Data(broken.utf8))
            XCTAssertEqual(archive.session, active)
            XCTAssertEqual(archive.history?.preferred(for: library), .view)
            XCTAssertEqual(archive.history?.combinationCount, 0)
            XCTAssertNil(archive.history?.preferredRoutine(for: long))
        }
    }

    func testDamagedArchiveBranchKeepsItsValidSibling() throws {
        var history = FeedbackHistory()
        history.record(try session(library, .view, .better))
        var active = try session(library, .quiet, .same)
        active.note = "回来看第 8 页"
        active.card = ReturnCard(nextAction: "看第 8 页")
        let data = try JSONEncoder().encode(RestArchive(session: active, history: history))
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        func decode(_ value: [String: Any]) throws -> RestArchive {
            try JSONDecoder().decode(RestArchive.self, from: JSONSerialization.data(withJSONObject: value))
        }

        var damaged = saved
        damaged["history"] = []
        let recovered = try decode(damaged)
        XCTAssertEqual(recovered.session, active)
        XCTAssertNil(recovered.history)

        var snapshot = try XCTUnwrap(saved["session"] as? [String: Any])
        snapshot["feedback"] = "unknown"
        damaged = saved
        damaged["session"] = snapshot
        let missingRating = try decode(damaged)
        active.feedback = nil
        XCTAssertEqual(missingRating.session, active)
        XCTAssertEqual(missingRating.history, history)

        // A bad deadline must never start a new timer or take the ratings with it.
        snapshot["endAt"] = "unknown"
        damaged["session"] = snapshot
        let ratingsOnly = try decode(damaged)
        XCTAssertNil(ratingsOnly.session)
        XCTAssertEqual(ratingsOnly.history, history)
        XCTAssertThrowsError(try decode(["session": snapshot]))
    }

    func testBrokenContextSkipsOnlyItsGroupInBothHistoryFormats() throws {
        var history = FeedbackHistory()
        history.record(try session(library, .view, .better))
        let dorm = RestDraft(minutes: 10, scene: .dorm, need: .stiff)
        history.record(try session(dorm, .ease, .better))
        let current = String(decoding: try JSONEncoder().encode(history), as: UTF8.self)
        let legacy = """
        {"groups":[
          {"scene":"dorm","need":"stiff","minutes":3},[{"plan":"ease","feedback":"better","extended":false}],
          {"scene":"library","need":"tired","minutes":3},[{"plan":"view","feedback":"better","extended":false}]
        ]}
        """
        for json in [current, legacy] {
            let damaged = json.replacingOccurrences(of: "dorm", with: "unknown")
            let recovered = try JSONDecoder().decode(FeedbackHistory.self, from: Data(damaged.utf8))
            XCTAssertEqual(recovered.count, 1)
            XCTAssertEqual(recovered.preferred(for: library), .view)
            XCTAssertEqual(recovered.combinationCount, 0)
        }
    }

    func testCombinationRequiresTheFullContextAndCurrentPermissionForEveryStep() throws {
        var draft = RestDraft(minutes: 15, scene: .library)
        draft.setFeelings([.stiff, .eyes])
        let rest = try session(draft, .ease, .better)
        var history = FeedbackHistory()
        history.record(rest)
        let text = RestDraft(minutes: 15, scene: .library, need: .stiff, verifiedEyes: true)
        XCTAssertEqual(history.preferredRoutine(for: text), rest.routine)
        XCTAssertNil(history.preferredRoutine(for: draft, excludingView: true))
        let changes: [(inout RestDraft) -> Void] = [
            { $0.scene = .dorm }, { $0.minutes = 14 }, { $0.setFeelings([.stiff]) },
            { $0.setFeelings([.eyes]) }, { $0.setFeelings([.eyes, .stiff, .sleepy]) },
            { $0.excludesStretch = true }, { $0.declinedExercise = true },
            { $0.excludesView = true }, { $0.quietOnly = true }, { $0.note = "未核实" }
        ]
        for change in changes {
            var revised = draft
            change(&revised)
            XCTAssertNil(history.preferredRoutine(for: revised))
        }
        draft.canLeave = true
        draft.wantsWalk = true
        XCTAssertNil(history.preferredRoutine(for: draft))
        let walk = try session(draft, .walk, .better)
        history.record(walk)
        XCTAssertEqual(history.preferredRoutine(for: draft), walk.routine)
        draft.canLeave = false
        XCTAssertEqual(history.preferredRoutine(for: draft), rest.routine)
        draft.declinedExercise = true
        XCTAssertNil(history.preferredRoutine(for: draft))
    }

    func testCombinationNeverLearnsWithoutFeedbackContextOrCompletedTime() throws {
        var history = FeedbackHistory()
        let draft = RestDraft(minutes: 10, scene: .dorm, need: .stiff)
        let current = try session(draft, .ease, .better)
        history.record(current, at: current.endAt.addingTimeInterval(-1))
        history.record(try session(draft, .ease, nil))
        history.record(try session(RestDraft(minutes: 10, need: .stiff), .ease, .better))
        history.record(try session(RestDraft(minutes: 10, scene: .dorm), .view, .better))
        XCTAssertEqual(history.combinationCount, 0)
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(current)) as? [String: Any])
        old["endedEarly"] = nil
        let legacy = try JSONDecoder().decode(RestSession.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertTrue(legacy.isValid)
        XCTAssertEqual(legacy.routine, current.routine)
        history.record(legacy)
        XCTAssertNil(history.preferredRoutine(for: draft))
    }

    func testIncompleteRatingSupersedesTheSameRoutineAndStoresOnlyLocalFlags() throws {
        let draft = RestDraft(minutes: 15, scene: .library, need: .stiff)
        var history = FeedbackHistory()
        let complete = try session(draft, .ease, .better)
        history.record(complete)
        XCTAssertEqual(history.preferredRoutine(for: draft), complete.routine)
        var skipped = complete
        XCTAssertTrue(skipped.skipStep(0, at: skipped.endAt.addingTimeInterval(-870)))
        history.record(skipped)
        XCTAssertNil(history.preferredRoutine(for: draft))
        var early = complete
        early.note = "PRIVATE-NOTE"
        early.card = ReturnCard(nextAction: "PRIVATE-ACTION")
        early.finishEarly(at: early.endAt.addingTimeInterval(-1))
        early.extend(at: early.endAt)
        history.record(early)
        XCTAssertEqual(history.combinationCount, 3)
        XCTAssertNil(history.preferredRoutine(for: draft))
        let data = try JSONEncoder().encode(history)
        let json = String(decoding: data, as: UTF8.self)
        for field in ["skipped", "extended", "endedEarly"] {
            XCTAssertTrue(json.contains("\"\(field)\":true"))
        }
        for field in ["PRIVATE", "endAt", "extensionMinutes", "allowsAmbientSound", "skips"] {
            XCTAssertFalse(json.contains(field))
        }
        let restored = try JSONDecoder().decode(FeedbackHistory.self, from: data)
        XCTAssertEqual(restored, history)
        XCTAssertNil(restored.preferredRoutine(for: draft))
    }
}
