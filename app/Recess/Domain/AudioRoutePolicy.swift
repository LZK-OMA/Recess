import Foundation

/// 授权只属于一次手动播放，不写入休息记录或用户设置。
struct AudioRoutePolicy {
    struct Output: Equatable {
        enum Kind { case wired, bluetoothA2DP, bluetoothHFP, bluetoothLE, other }
        let kind: Kind
        let uid: String
        let name: String
    }

    struct Confirmation: Equatable {
        // 同一台设备重连后，旧弹窗也不能批准新的播放请求。
        fileprivate let id = UUID()
        fileprivate let output: Output
        var name: String { output.name }
    }

    private(set) var pending: Confirmation?
    private var approved: Output?

    init() {}

    mutating func request(_ outputs: [Output]) {
        invalidate()
        guard outputs.count == 1, let output = outputs.first else { return }
        switch output.kind {
        case .wired:
            approved = output
        case .bluetoothA2DP, .bluetoothHFP, .bluetoothLE:
            guard !output.uid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !output.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            pending = Confirmation(output: output)
        case .other:
            break
        }
    }

    mutating func confirm(_ request: Confirmation, outputs: [Output]) -> Bool {
        guard pending == request else { return false }
        pending = nil
        guard outputs == [request.output] else { return false }
        approved = request.output
        return true
    }

    mutating func validate(_ outputs: [Output]) -> Bool {
        guard let approved else { return false }
        guard outputs == [approved] else {
            invalidate()
            return false
        }
        return true
    }

    mutating func invalidate() {
        pending = nil
        approved = nil
    }
}
