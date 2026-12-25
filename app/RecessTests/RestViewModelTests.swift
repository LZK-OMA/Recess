import Foundation
import XCTest
@testable import Recess

final class RestViewModelTests: XCTestCase {
    private var now = Date(timeIntervalSince1970: 1_700_000_000)
    private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    private var store: RestStore { RestStore(file: directory.appendingPathComponent("rest.json")) }
    private let sampleG = RestDraft(minutes: 1, scene: .library, note: "别开声音。回来核对表格第二列。")
    private let library = RestDraft(minutes: 3, scene: .library, need: .tired)

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
        try super.tearDownWithError()
    }

    // 每次都从同一份磁盘记录重建，模拟应用进程退出后再次启动。
    private func launch(file: StaticString = #filePath, line: UInt = #line) -> RestViewModel {
        let model = RestViewModel(store: store, now: { self.now })
        XCTAssertNil(model.errorMessage, file: file, line: line)
        return model
    }

    func testSampleGStartsOnceAndRestoresOnBothSidesOfDeadline() throws {
        var model = launch()
        model.draft = sampleG
        model.suggest()
        XCTAssertEqual(model.page, .confirm)
        XCTAssertEqual(model.plan, .quiet)
        XCTAssertNil(model.reminderDate)
        XCTAssertNil(try store.read().session)

        now.addTimeInterval(12)
        model.start()
        let deadline = now.addingTimeInterval(60)
        XCTAssertEqual(model.page, .resting)
        XCTAssertEqual(model.reminderDate, deadline)
        XCTAssertEqual(model.draft, RestDraft())
        now.addTimeInterval(5)
        model.start()
        model.start(timerOnly: true)

        model = launch()
        XCTAssertEqual(model.page, .resting)
        XCTAssertEqual(model.reminderDate, deadline)
        XCTAssertEqual(model.session?.plan, .quiet)
        XCTAssertEqual(model.session?.note, sampleG.note)

        now = deadline
        model.refresh()
        XCTAssertEqual(model.page, .result)
        XCTAssertNil(model.reminderDate)
        model = launch()
        XCTAssertEqual(model.page, .result)
        XCTAssertEqual(model.session?.note, sampleG.note)
        XCTAssertNil(model.reminderDate)
    }

    func testExtensionRestoresNewDeadlineAndLeavingClearsOriginalNote() throws {
        var model = launch()
        model.draft = sampleG
        model.suggest()
        model.start()
        now.addTimeInterval(90)
        model = launch()
        XCTAssertEqual(model.page, .result)
        model.extend()
        let extendedDeadline = now.addingTimeInterval(60)
        XCTAssertEqual(model.page, .resting)
        XCTAssertEqual(model.reminderDate, extendedDeadline)
        model = launch()
        XCTAssertEqual(model.page, .resting)
        XCTAssertEqual(model.reminderDate, extendedDeadline)
        XCTAssertEqual(model.session?.note, sampleG.note)

        now = extendedDeadline
        model.refresh()
        XCTAssertEqual(model.page, .result)
        XCTAssertEqual(model.session?.note, sampleG.note)
        model.leave()
        XCTAssertEqual(model.page, .home)
        XCTAssertNil(model.session)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.file.path))
        model = launch()
        XCTAssertEqual(model.page, .home)
        XCTAssertEqual(model.draft, RestDraft())
        XCTAssertNil(try store.read().session)
    }

    func testEarlyFinishExpiresOnColdLaunchExactlyOneDayAfterTap() throws {
        var model = launch()
        model.setPersonalization(true)
        model.draft = sampleG
        model.start(timerOnly: true)
        now.addTimeInterval(8)
        model.finishEarly()
        XCTAssertEqual(model.page, .result)
        XCTAssertNil(model.reminderDate)
        XCTAssertEqual(try store.read().session?.endAt, now)

        now.addTimeInterval(86_399)
        model = launch()
        XCTAssertEqual(model.page, .result)
        XCTAssertEqual(model.session?.note, sampleG.note)
        now.addTimeInterval(1)
        model = launch()
        XCTAssertEqual(model.page, .home)
        XCTAssertNil(model.session)
        XCTAssertTrue(model.personalized)
        XCTAssertNil(try store.read().session)
    }

    func testEditsAndDeletionSurviveRestartWithoutClosingSession() {
        var model = launch()
        model.draft = library
        model.suggest()
        model.swap()
        XCTAssertEqual(model.plan, .view)
        model.editNote(sampleG.note)
        XCTAssertEqual(model.plan, .quiet)
        model.start()
        XCTAssertEqual(model.session?.note, sampleG.note)
        model.finishEarly()
        let revision = "回来核对第三列。"
        model.editNote(revision)
        model = launch()
        XCTAssertEqual(model.session?.note, revision)
        model.editNote("")
        model = launch()
        XCTAssertEqual(model.page, .result)
        XCTAssertEqual(model.session?.note, "")
        model.extend()
        XCTAssertEqual(launch().session?.note, "")
    }

    private func rateDistantView(in model: RestViewModel) {
        model.draft = library
        model.suggest()
        model.swap()
        XCTAssertEqual(model.plan, .view)
        model.start()
        model.finishEarly()
        model.rate(.better)
        model.leave()
    }

    func testHistoryRequiresOptInAndClearKeepsTheOptIn() {
        var model = launch()
        rateDistantView(in: model)
        model = launch()
        XCTAssertFalse(model.personalized)
        XCTAssertEqual(model.historyCount, 0)

        model.setPersonalization(true)
        rateDistantView(in: model)
        XCTAssertEqual(launch().historyCount, 1)
        model.clearHistory()
        model = launch()
        XCTAssertTrue(model.personalized)
        XCTAssertEqual(model.historyCount, 0)
        rateDistantView(in: model)
        model.setPersonalization(false)
        model = launch()
        XCTAssertFalse(model.personalized)
        model.setPersonalization(true)
        XCTAssertEqual(model.historyCount, 0)
    }

    func testDistantViewExclusionOverridesHistoryOnlyForThisBreak() {
        var model = launch()
        model.setPersonalization(true)
        rateDistantView(in: model)
        model = launch()
        model.draft = library
        model.suggest()
        XCTAssertEqual(model.plan, .view)
        XCTAssertTrue(model.matchesHistory)
        model.excludeDistantView()
        XCTAssertEqual(model.plan, .quiet)
        XCTAssertFalse(model.matchesHistory)
        XCTAssertFalse(model.canSwap)
        model.changeConditions()
        model.suggest()
        XCTAssertEqual(model.plan, .quiet)
        XCTAssertFalse(model.canSwap)
        model.swap()
        XCTAssertEqual(model.plan, .quiet)

        model.start()
        model.finishEarly()
        model.leave()
        XCTAssertEqual(model.historyCount, 1)
        model.draft = library
        model.suggest()
        XCTAssertEqual(model.plan, .view)
        XCTAssertTrue(model.matchesHistory)
    }
}
