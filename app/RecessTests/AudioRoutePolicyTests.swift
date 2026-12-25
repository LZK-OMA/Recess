import XCTest
@testable import Recess

final class AudioRoutePolicyTests: XCTestCase {
    private typealias Output = AudioRoutePolicy.Output
    private let wired = Output(kind: .wired, uid: "jack", name: "耳机")
    private let bluetooth = Output(kind: .bluetoothA2DP, uid: "bt1", name: "蓝牙设备")
    private let speaker = Output(kind: .other, uid: "phone", name: "扬声器")

    func testSingleWiredHeadphonesCanPlayWithoutConfirmation() {
        var policy = AudioRoutePolicy()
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
            policy.request(outputs)
            XCTAssertNil(policy.pending)
            XCTAssertFalse(policy.validate(outputs))
        }
    }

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
