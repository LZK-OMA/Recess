import Combine
import SwiftUI
import UIKit

@main
struct RecessApp: App {
    @State private var model: RestViewModel
    @State private var reminders = BreakReminders()

    init() {
        var directory = URL.applicationSupportDirectory.appending(path: "Recess", directoryHint: .isDirectory)
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-recess-ui-testing") {
            directory = directory.appending(path: "UITests", directoryHint: .isDirectory)
            let testStore = RestStore(file: directory.appending(path: "break.json"))
            if arguments.contains("-recess-ui-testing-reset") {
                try? testStore.write(RestArchive())
            }
        }
        #endif
        let store = RestStore(file: directory.appending(path: "break.json"))
        let model = RestViewModel(store: store)
        #if DEBUG
        if arguments.contains("-recess-ui-testing") && arguments.contains("-recess-fail-result-edit") {
            model.failNextResultEditForTesting = true
        }
        #endif
        _model = State(initialValue: model)
    }

    var body: some Scene {
        WindowGroup {
            RestFlow(model: model, reminders: reminders)
        }
    }
}

private struct RestFlow: View {
    let model: RestViewModel
    let reminders: BreakReminders
    @Environment(\.scenePhase) private var phase
    @State private var ready = false
    @State private var clockRevision = 0

    private struct Wakeup: Equatable {
        let deadline: Date?
        let clockRevision: Int
    }

    private var deadline: Date? {
        guard let session = model.session else { return nil }
        return model.page == .result ? session.endAt.addingTimeInterval(86_400) : session.endAt
    }

    var body: some View {
        ZStack {
            RecessStyle.paper.ignoresSafeArea()
            switch model.page {
            case .home:
                NavigationStack {
                    HomeView(model: model, reminders: reminders)
                        .toolbar(.hidden, for: .navigationBar)
                }
            case .confirm:
                SuggestionView(model: model)
            case .resting:
                if let session = model.session {
                    RestingView(model: model, session: session,
                                remindersNotice: reminders.restingNotice(for: session.endAt))
                }
            case .result:
                if let session = model.session {
                    ResultView(model: model, session: session)
                }
            }
        }
        .foregroundStyle(RecessStyle.ink)
        .tint(RecessStyle.green)
        .overlay { if !ready || phase != .active { RecessStyle.paper.ignoresSafeArea() } }
        .sheet(item: Binding(
            get: { model.consent },
            set: { if $0 == nil && model.consent != nil { model.dismissConsent() } }
        ), onDismiss: {
            #if DEBUG
            model.consentSheetDidClose()
            #endif
        }) { consent in
            DeepSeekConsentView(consent: consent, model: model)
        }
        .onChange(of: phase, initial: true) { _, phase in
            #if DEBUG && targetEnvironment(simulator) && !RECESS_FIXTURE
            if phase == .active { reminders.b01?.event(.active) }
            if phase == .background { reminders.b01?.event(.background) }
            #endif
            if phase == .active {
                model.refresh()
                clockRevision += 1
            }
            ready = phase == .active
        }
        .onChange(of: model.reminderDate, initial: true) { _, date in
            reminders.update(endAt: date)
        }
        .task(id: phase) {
            if phase == .active { await reminders.refreshAuthorization() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            model.refresh()
            clockRevision += 1
            reminders.update(endAt: model.reminderDate)
        }
        .task(id: Wakeup(deadline: deadline, clockRevision: clockRevision)) {
            guard let deadline else { return }
            while !Task.isCancelled {
                let interval = deadline.timeIntervalSinceNow
                if interval <= 0 {
                    model.refresh()
                    return
                }
                // Wake only at the next transition. Display ticks belong to TimelineView.
                do { try await Task.sleep(for: .seconds(min(interval, 86_400))) }
                catch { return }
            }
        }
        .alert("本机存储", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}
