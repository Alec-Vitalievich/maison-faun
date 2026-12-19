import AppIntents
import Foundation

// These types belong to BOTH targets. LiveActivityIntent runs perform() in the
// containing app, so the widget never opens the app's private data container.
// No App Group or paid-only entitlement is needed for this architecture.
struct ChangeCountIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Change knitting counter"
    static var openAppWhenRun = false
    static var isDiscoverable = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "Project ID") var projectID: String
    @Parameter(title: "Counter ID") var counterID: String
    @Parameter(title: "Amount") var amount: Int

    init() {}
    init(projectID: String, counterID: String, amount: Int) {
        self.projectID = projectID; self.counterID = counterID; self.amount = amount
    }

    @MainActor func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        guard let project = UUID(uuidString: projectID), let counter = UUID(uuidString: counterID), [-1, 1].contains(amount) else {
            throw PurlError.message("Invalid counter action.")
        }
        guard AppStore.shared.project(project)?.selectedCounter?.id == counter else {
            await LiveActivityController.shared.refresh()
            return .result()
        }
        try AppStore.shared.count(projectID: project, counterID: counter, delta: amount)
        await LiveActivityController.shared.refresh()
        #endif
        return .result()
    }
}

struct SetTimerIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Pause or resume knitting"
    static var openAppWhenRun = false
    static var isDiscoverable = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed
    @Parameter(title: "Project ID") var projectID: String
    @Parameter(title: "Running") var running: Bool

    init() {}
    init(projectID: String, running: Bool) { self.projectID = projectID; self.running = running }

    @MainActor func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        guard let project = UUID(uuidString: projectID) else { throw PurlError.message("Invalid project.") }
        try AppStore.shared.setTimer(projectID: project, running: running)
        await LiveActivityController.shared.refresh()
        #endif
        return .result()
    }
}

struct NextCounterIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Select next knitting counter"
    static var openAppWhenRun = false
    static var isDiscoverable = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed
    @Parameter(title: "Project ID") var projectID: String

    init() {}
    init(projectID: String) { self.projectID = projectID }

    @MainActor func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        guard let project = UUID(uuidString: projectID) else { throw PurlError.message("Invalid project.") }
        try AppStore.shared.changeProject(project) { $0.selectNextCounter() }
        await LiveActivityController.shared.refresh()
        #endif
        return .result()
    }
}

struct DismissRowNotesIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Dismiss knitting row notes"
    static var openAppWhenRun = false
    static var isDiscoverable = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed
    @Parameter(title: "Project ID") var projectID: String
    init() {}
    init(projectID: String) { self.projectID = projectID }
    @MainActor func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        guard let id = UUID(uuidString: projectID) else { throw PurlError.message("Invalid project.") }
        let ids = Set((AppStore.shared.data.pendingReminders ?? []).filter { $0.projectID == id }.map(\.id))
        try AppStore.shared.dismissReminders(ids: ids)
        await LiveActivityController.shared.refresh()
        #endif
        return .result()
    }
}
