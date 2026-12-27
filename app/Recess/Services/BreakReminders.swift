import Foundation
import Observation
import UserNotifications

@MainActor
@Observable
final class BreakReminders {
    private static let preference = "recess.breakRemindersEnabled"
    private let identifier = "recess.breakEnded"
    private let center: UNUserNotificationCenter?
    private let deniedMessage = "通知未开启，仍可正常计时。可在系统设置中允许 Recess 发送通知。"

    private(set) var enabled: Bool {
        didSet {
            if center != nil { UserDefaults.standard.set(enabled, forKey: Self.preference) }
        }
    }
    private(set) var requesting = false
    var notice: String?
    private var scheduledEnd: Date?

    @ObservationIgnored private var authorizationID: UUID?
    @ObservationIgnored private var endAt: Date?
    @ObservationIgnored private var scheduling: Task<Void, Never>?
    #if DEBUG && targetEnvironment(simulator) && !RECESS_FIXTURE
    let b01 = B01Trace()
    #endif

    init() {
        #if DEBUG
        // UI 测试只模拟本次进程中的开关，不接触用户的偏好和待发通知。
        if ProcessInfo.processInfo.arguments.contains("-recess-ui-testing") {
            center = nil
            enabled = false
            return
        }
        #endif
        center = .current()
        enabled = UserDefaults.standard.bool(forKey: Self.preference)
    }

    func setEnabled(_ value: Bool) async {
        notice = nil
        guard let center else {
            enabled = value
            return
        }
        if value {
            guard !requesting else { return }
            let id = UUID()
            authorizationID = id
            requesting = true
            let granted = try? await center.requestAuthorization(options: [.alert])
            guard authorizationID == id else { return }
            enabled = granted == true
            if !enabled {
                notice = granted == nil ? "暂时无法启用到点提醒，请稍后再试。" : deniedMessage
            }
        } else {
            enabled = false
        }
        authorizationID = nil
        requesting = false
        update(endAt: endAt)
    }

    func restingNotice(for deadline: Date) -> String? {
        if let notice { return notice }
        guard enabled else { return "到点提醒已关闭" }
        // A saved preference is not proof that the notification was scheduled.
        return scheduledEnd == deadline ? "已设置到点提醒" : nil
    }

    /// System Settings can change while a break is in progress. Never request access here.
    func refreshAuthorization() async {
        guard enabled, !requesting, let center else { return }
        let settings = await center.notificationSettings()
        guard !Task.isCancelled, enabled, !requesting, settings.authorizationStatus != .authorized else { return }
        enabled = false
        notice = deniedMessage
        update(endAt: endAt)
    }

    func update(endAt: Date?) {
        guard let center else { return }
        self.endAt = endAt
        scheduledEnd = nil
        if enabled { notice = nil }
        let previous = scheduling
        previous?.cancel()
        if !enabled || (endAt?.timeIntervalSinceNow ?? 0) <= 0 {
            removePending()
        }
        guard enabled else { return }

        // 旧请求可能已进入系统的 add。等它完成并清理后，再安排最新时刻。
        scheduling = Task { [weak self] in
            await previous?.value
            guard !Task.isCancelled, let self else { return }
            let settings = await center.notificationSettings()
            guard !Task.isCancelled else { return }
            guard settings.authorizationStatus == .authorized else {
                enabled = false
                notice = deniedMessage
                removePending()
                return
            }
            guard let endAt else { return }
            let interval = endAt.timeIntervalSinceNow
            guard interval > 0 else {
                removePending()
                return
            }

            let content = UNMutableNotificationContent()
            content.body = "休息时间到了"
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
            do {
                try await center.add(request)
                if Task.isCancelled {
                    removePending()
                } else {
                    scheduledEnd = endAt
                    notice = nil
                    #if DEBUG && targetEnvironment(simulator) && !RECESS_FIXTURE
                    b01?.scheduled(request, at: endAt)
                    #endif
                }
            } catch {
                removePending()
                if !Task.isCancelled { notice = "这次未能设置到点提醒，计时会继续。" }
            }
        }
    }

    private func removePending() {
        scheduledEnd = nil
        center?.removePendingNotificationRequests(withIdentifiers: [identifier])
        #if DEBUG && targetEnvironment(simulator) && !RECESS_FIXTURE
        b01?.event(.removeRequested)
        #endif
    }
}

#if DEBUG && targetEnvironment(simulator) && !RECESS_FIXTURE
/// Only the opted-in simulator run writes a private, per-launch marker.
/// Never include the notification text, the note, or an absolute timestamp.
@MainActor
final class B01Trace {
    enum Event: String { case active, background, removeRequested }
    private let file: URL
    private var deadline: Date?
    private var lines = ""

    init?() {
        guard !ProcessInfo.processInfo.arguments.contains("-recess-ui-testing"),
              let flag = ProcessInfo.processInfo.environment["RECESS_B01"],
              let token = UUID(uuidString: flag),
              let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        else { return nil }
        try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        file = cache.appendingPathComponent("recess-b01-\(token.uuidString).log")
        write("ready")
    }

    func scheduled(_ request: UNNotificationRequest, at deadline: Date) {
        self.deadline = deadline
        let content = request.content
        let generic = content.title.isEmpty && content.subtitle.isEmpty && content.body == "休息时间到了"
        let once = request.trigger?.repeats == false
        write("scheduled silent=\(content.sound == nil) generic=\(generic) once=\(once)")
    }

    func event(_ event: Event) {
        if deadline != nil { write(event.rawValue) }
    }

    private func write(_ line: String) {
        let remaining = deadline.map { " remainingMs=\(Int(($0.timeIntervalSinceNow * 1000).rounded()))" }
        lines += line + (remaining ?? "") + "\n"
        // Publish a complete snapshot immediately, even just before suspension.
        try? lines.write(to: file, atomically: true, encoding: .utf8)
    }
}
#endif
