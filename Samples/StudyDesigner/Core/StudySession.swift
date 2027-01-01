import Observation

// One session per window. Invalidate synchronously, before SwiftUI schedules
// the next task. A canceled edit may finish after another edit with identical inputs.
@MainActor
@Observable
final class StudySession {
    var inputs = StudyInputs() {
        didSet {
            revision += 1
            page = nil
            failure = nil
        }
    }
    private(set) var revision = 0
    private(set) var page: StudyPlan?
    private(set) var failure: String?
    private let planner = StudyPlanner()

    func refresh(_ revision: Int) async {
        guard revision == self.revision, let request = inputs.request else { return }
        do {
            try await Task.sleep(for: .milliseconds(160))
            let plan = try await planner.plan(request)
            try Task.checkCancellation()
            publish(plan, revision: revision)
        } catch {
            guard !Task.isCancelled, revision == self.revision else { return }
            failure = "The calculation did not finish. Check the gain, spread and target, then try again."
        }
    }

    func publish(_ plan: StudyPlan, revision: Int) {
        guard revision == self.revision, inputs.request == plan.request else { return }
        page = plan
    }
}
