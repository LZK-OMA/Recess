import XCTest
#if os(iOS)
import AVFoundation
#endif
@testable import Recess

final class AudioRoutePolicyTests: XCTestCase {
    private typealias Output = AudioRoutePolicy.Output
    private let wired = Output(kind: .wired, uid: "jack", name: "耳机")
    private let bluetooth = Output(kind: .bluetoothA2DP, uid: "bt1", name: "蓝牙设备")
    private let speaker = Output(kind: .other, uid: "phone", name: "扬声器")
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    func testSingleWiredHeadphonesCanPlayWithoutConfirmation() {
        var policy = AudioRoutePolicy()
        XCTAssertTrue(AudioRoutePolicy.canRequest([wired]))
        XCTAssertFalse(policy.validate([wired]))
        policy.request([wired])
        XCTAssertNil(policy.pending)
        XCTAssertTrue(policy.validate([wired]))
        XCTAssertFalse(policy.validate([speaker]))
        XCTAssertFalse(policy.validate([wired]))
    }

    func testEveryBluetoothProfileNeedsConfirmationForEachPlayback() throws {
        for kind in [Output.Kind.bluetoothA2DP, .bluetoothHFP, .bluetoothLE] {
            var policy = AudioRoutePolicy()
            let device = Output(kind: kind, uid: "bt1", name: "书桌音箱")
            policy.request([device])
            let request = try XCTUnwrap(policy.pending)
            XCTAssertEqual(request.name, device.name)
            XCTAssertFalse(policy.validate([device]))
            XCTAssertTrue(policy.confirm(request, outputs: [device]))
            XCTAssertNil(policy.pending)
            XCTAssertTrue(policy.validate([device]))
            policy.invalidate()
            XCTAssertFalse(policy.validate([device]))
            policy.request([device])
            XCTAssertNotNil(policy.pending)
            XCTAssertFalse(policy.validate([device]))
        }
    }

    func testMissingAmbiguousAndUnsupportedOutputsStaySilent() {
        let anonymous = Output(kind: .bluetoothLE, uid: "bt", name: "  \n")
        let unidentified = Output(kind: .bluetoothHFP, uid: "", name: "蓝牙耳机")
        for outputs in [[], [speaker], [anonymous], [unidentified], [wired, speaker],
                        [bluetooth, wired], [bluetooth, bluetooth]] {
            var policy = AudioRoutePolicy()
            XCTAssertFalse(AudioRoutePolicy.canRequest(outputs))
            policy.request(outputs)
            XCTAssertNil(policy.pending)
            XCTAssertFalse(policy.validate(outputs))
        }
    }

    func testAmbientMenuRequiresOneControllableOutputAndPlayableLocalFiles() throws {
        let session = try XCTUnwrap(RestSession(draft: .fresh, plan: .quiet, now: start))
        XCTAssertEqual(AmbientSound.allCases.map(\.title), ["雨声", "林间鸟鸣", "海浪声"])
        for outputs in [[], [speaker], [wired, bluetooth], [wired, speaker]] {
            let options = AmbientSound.available(for: session, at: start, outputs: outputs) { _ in
                XCTFail("No resource should be opened before a headphone route is available.")
                return nil
            }
            XCTAssertTrue(options.isEmpty)
        }
        let rain = URL(fileURLWithPath: "/RecessRain.m4a")
        for output in [wired, bluetooth] {
            let options = AmbientSound.available(for: session, at: start, outputs: [output]) { sound in
                switch sound {
                case .rain: return rain
                case .forest: return nil
                case .sea: return URL(string: "https://example.invalid/RecessSea.m4a")
                }
            }
            XCTAssertEqual(options, [.rain: rain])
            XCTAssertTrue(AmbientSound.available(for: session, at: start, outputs: [output]) { _ in nil }.isEmpty)
        }
    }

    func testAmbientOptionsCannotOverrideSilenceGuideTimerOrDeadline() throws {
        let cases: [(RestDraft, RestPlan)] = [
            (.fresh, .timer),
            (RestDraft(minutes: 5, wantsGuide: true), .guide),
            (RestDraft(minutes: 5, soundChosen: true), .quiet),
            (RestDraft(minutes: 5, need: .quiet), .quiet),
            (RestDraft(minutes: 5, note: "尚待复核的描述"), .quiet)
        ]
        func assertHidden(_ session: RestSession, at date: Date) {
            let available = AmbientSound.available(for: session, at: date, outputs: [wired]) { _ in
                XCTFail("This session must not offer sound.")
                return nil
            }
            XCTAssertTrue(available.isEmpty)
        }
        for (draft, plan) in cases {
            assertHidden(try XCTUnwrap(RestSession(draft: draft, plan: plan, now: start)), at: start)
        }
        var session = try XCTUnwrap(RestSession(draft: .fresh, plan: .view, now: start))
        assertHidden(session, at: session.endAt)
        let early = start.addingTimeInterval(20)
        session.finishEarly(at: early)
        assertHidden(session, at: early)
        session.extend(at: early)
        XCTAssertEqual(session.remaining(at: early), 60)
        assertHidden(session, at: early)
    }

    func testRediscoveringAmbientFilesDoesNotApproveBluetoothOrResumePlayback() throws {
        var policy = AudioRoutePolicy()
        let session = try XCTUnwrap(RestSession(draft: .fresh, plan: .quiet, now: start))
        for _ in 0..<2 {
            let options = AmbientSound.available(for: session, at: start, outputs: [bluetooth]) {
                URL(fileURLWithPath: "/" + $0.rawValue + ".m4a")
            }
            XCTAssertEqual(options.count, 3)
            XCTAssertNil(policy.pending)
            XCTAssertFalse(policy.validate([bluetooth]))
            policy.request([bluetooth])
            let request = try XCTUnwrap(policy.pending)
            XCTAssertFalse(policy.validate([bluetooth]))
            XCTAssertTrue(policy.confirm(request, outputs: [bluetooth]))
            XCTAssertTrue(policy.validate([bluetooth]))
            policy.invalidate()
            XCTAssertFalse(policy.confirm(request, outputs: [bluetooth]))
        }
    }

    #if os(iOS)
    func testAppBundleContainsThreeDecodableAmbientLoopsWithoutStartingPlayback() throws {
        for sound in AmbientSound.allCases {
            let url = try XCTUnwrap(sound.resourceURL(), sound.rawValue)
            XCTAssertGreaterThan(try AVAudioFile(forReading: url).length, 0)
            let player = try AVAudioPlayer(contentsOf: url)
            XCTAssertGreaterThan(player.duration, 0)
            XCTAssertFalse(player.isPlaying)
        }
    }
    #endif

    func testDismissedConfirmationCannotApproveReconnectedDevice() throws {
        var policy = AudioRoutePolicy()
        policy.request([bluetooth])
        let dismissed = try XCTUnwrap(policy.pending)
        policy.invalidate()
        XCTAssertFalse(policy.confirm(dismissed, outputs: [bluetooth]))
        policy.request([bluetooth])
        let current = try XCTUnwrap(policy.pending)
        XCTAssertFalse(policy.confirm(dismissed, outputs: [bluetooth]))
        XCTAssertFalse(policy.validate([bluetooth]))
        XCTAssertTrue(policy.confirm(current, outputs: [bluetooth]))
    }

    func testDeviceChangesInvalidatePendingAndActivePlayback() throws {
        let sameName = Output(kind: .bluetoothA2DP, uid: "bt2", name: bluetooth.name)
        let renamed = Output(kind: .bluetoothA2DP, uid: bluetooth.uid, name: "另一设备")
        let changedProfile = Output(kind: .bluetoothHFP, uid: bluetooth.uid, name: bluetooth.name)
        for changed in [[], [sameName], [renamed], [changedProfile], [wired], [speaker], [bluetooth, speaker]] {
            var policy = AudioRoutePolicy()
            policy.request([bluetooth])
            let request = try XCTUnwrap(policy.pending)
            XCTAssertFalse(policy.confirm(request, outputs: changed))
            XCTAssertNil(policy.pending)
            XCTAssertFalse(policy.confirm(request, outputs: [bluetooth]))

            policy.request([bluetooth])
            let fresh = try XCTUnwrap(policy.pending)
            XCTAssertTrue(policy.confirm(fresh, outputs: [bluetooth]))
            XCTAssertFalse(policy.validate(changed))
            XCTAssertFalse(policy.validate([bluetooth]))
        }
    }
}
