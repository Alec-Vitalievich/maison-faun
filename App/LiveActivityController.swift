import ActivityKit
import Foundation
import OSLog

@MainActor
final class LiveActivityController {
    static let shared = LiveActivityController()
    private var revision = 0
    private var generation = 0
    private var worker: Task<Void, Never>?
    private let logger = Logger(subsystem: "PurlBloom", category: "LiveActivity")

    private func content(for project: KnittingProject) -> KnittingActivity.ContentState {
        let counter = project.selectedCounter
        let sectionTitle = project.pattern.flatMap { guide in
            guide.active.map { guide.wording($0.title) }
        }
        let index = project.counters.firstIndex { $0.id == counter?.id } ?? 0
        return KnittingActivity.ContentState(
            projectName: String(project.name.prefix(60)), counterID: counter?.id.uuidString ?? "",
            counterName: String(
                ((project.showingGuideCounter ? sectionTitle : nil) ?? counter?.name
                    ?? "Add a counter in the app").prefix(50)),
            count: project.displayCount,
            counterPosition: project.counters.isEmpty ? "0 counters" : "\(index + 1) of \(project.counters.count)",
            accumulated: project.clock.accumulated, startedAt: project.clock.startedAt,
            reminder: AppStore.shared.data.pendingReminders?.last(where: { $0.projectID == project.id }).map {
                String("Row \($0.row): \($0.text)".prefix(120))
            },
            simpleTimer: AppStore.shared.data.preferences?.simpleLockScreenTimer ?? false,
            snapshotElapsed: project.clock.elapsed(), snapshotDate: Date(),
            lastTapDate: counter?.lastTap?.date, lastTapDelta: counter?.lastTap?.delta, instruction: project.liveRow,
            canAdvance: project.showingGuideCounter ? !project.sectionAtEnd : project.displayCount < 999_999,
            canUndo: !project.showingGuideCounter
                || ((project.pattern?.active?.rowsWorked ?? 0) > 0 && project.pattern?.active?.isComplete != true)
        )
    }

    func show(projectID: UUID) async throws {
        try AppStore.shared.project(projectID)?.requireActive()
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            throw PurlError.message(
                "Live Activities are disabled. Enable them for Maison Faun in iPhone Settings, then try again.")
        }
        // Do not wait for the refresh worker: a stalled update must not prevent recovery.
        await hideAll()
        guard let project = AppStore.shared.project(projectID) else { return }
        _ = try Activity<KnittingActivity>.request(
            attributes: KnittingActivity(projectID: projectID.uuidString),
            content: ActivityContent(state: content(for: project), staleDate: nil), pushType: nil)
    }

    func hideAll() async {
        generation += 1
        worker?.cancel()
        worker = nil
        let activities = Activity<KnittingActivity>.activities
        _ = await bounded {
            for activity in activities { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    func scheduleRefresh() {
        revision += 1
        guard worker == nil else { return }
        let epoch = generation
        worker = Task { @MainActor in
            while !Task.isCancelled && epoch == self.generation {
                let observed = self.revision
                for activity in Activity<KnittingActivity>.activities {
                    guard epoch == self.generation, !Task.isCancelled else { return }
                    guard let id = UUID(uuidString: activity.attributes.projectID),
                        let project = AppStore.shared.project(id), project.review?.completedAt == nil
                    else {
                        _ = await self.bounded { await activity.end(nil, dismissalPolicy: .immediate) }
                        continue
                    }
                    let snapshot = self.content(for: project)
                    let completed = await self.bounded {
                        await activity.update(ActivityContent(state: snapshot, staleDate: nil))
                    }
                    if !completed {
                        self.logger.error("ActivityKit update timed out; restart controls from the project if needed.")
                    }
                }
                if observed == self.revision { break }
            }
            if epoch == self.generation { self.worker = nil }
        }
    }

    func refresh() async {
        scheduleRefresh()
        if let worker { _ = await bounded { await worker.value } }
    }

    /// A task-group timeout would still wait for a stuck child. This gate lets
    /// App Intent perform() finish even if the ActivityKit service never replies.
    private func bounded(_ operation: @escaping @MainActor () async -> Void) async -> Bool {
        await withCheckedContinuation { continuation in
            let gate = CompletionGate(continuation)
            let job = Task { @MainActor in
                await operation()
                gate.finish(true)
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if gate.finish(false) { job.cancel() }
            }
        }
    }
}

@MainActor
private final class CompletionGate {
    private var continuation: CheckedContinuation<Bool, Never>?
    init(_ continuation: CheckedContinuation<Bool, Never>) { self.continuation = continuation }
    @discardableResult func finish(_ result: Bool) -> Bool {
        guard let continuation else { return false }
        self.continuation = nil
        continuation.resume(returning: result)
        return true
    }
}
