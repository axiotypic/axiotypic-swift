import AxiotypicStatistics
import Foundation
import Testing

struct PlannerTests {
    @Test func firstPlan() async throws {
        var inputs = StudyInputs()
        #expect(inputs.gain.isEmpty)
        #expect(inputs.request == nil)
        inputs.gain = "5"
        let request = try #require(inputs.request)
        let page = try await StudyPlanner().plan(request)
        #expect(page.powerSize.size == 64)
        #expect(page.successSize?.size == 148)
        #expect(page.sizeNote.contains("148 people per group"))
        #expect(page.sizeNote.contains("95.2%"))
        #expect(page.estimateNote.contains("2.5%"))
        #expect(page.rows.contains { $0.size == 64 && $0.power == page.result.power })
        #expect(page.report(.markdown).contains("| 64 | 80.1% | 66.7% |"))
        #expect(page.report(.html).contains("<tr><td>64</td><td>80.1%</td><td>66.7%</td></tr>"))
    }

    @Test func reportRetainsValidInputs() async throws {
        let fields = StudyInputs(
            gain: "1.234567", spread: "12.3456", uncertain: false, level: "0.49999", target: "80.004")
        let page = try await StudyPlanner().plan(#require(fields.request))
        #expect(page.targetLabel == "80.004%")
        #expect(!page.sizeNote.contains("success"))
        for report in [page.report(.markdown), page.report(.html)] {
            #expect(report.contains("1.234567 points"))
            #expect(report.contains("12.3456 points"))
            #expect(report.contains("0.49999"))
        }
        #expect(StudyText.percent(0.0005) == "0.1%")
    }

    @Test func distinguishesTargetFromCeiling() async throws {
        let inputs = StudyInputs(gain: "5", target: "95.2")
        let page = try await StudyPlanner().plan(#require(inputs.request))
        #expect(page.successSize?.status == .largestSizeTooSmall)
        let notice = try #require(page.notices.first)
        #expect(notice.contains("95.22%"))
        #expect(page.report(.markdown).contains("95.22%"))
        #expect(page.report(.html).contains("95.22%"))
    }

    @Test func targetAtTheCeilingUsesTheSamePrecision() async throws {
        let ceiling = try NormalDistribution(mean: 5, standardDeviation: 3).upperProbability(0)
        let fields = StudyInputs(gain: "5", size: "2", target: String(ceiling * 100))
        let page = try await StudyPlanner().plan(#require(fields.request))
        #expect(page.successSize?.status == .outOfReach)
        #expect(page.ceilingLabel == page.targetLabel)
    }

    @Test func sizeRangeIncludesNearbyRecommendations() async throws {
        let inputs = StudyInputs(gain: "5", size: "10")
        let page = try await StudyPlanner().plan(#require(inputs.request))
        // The .NET planner expands the range for power (64) and then success (148).
        #expect(page.sizeCurve.upper == 200)
        #expect(page.rows.contains { $0.size == 64 && $0.power >= page.request.target })
        #expect(page.rows.contains { $0.size == 148 && ($0.success ?? 0) >= page.request.target })
    }

    @Test func tableKeepsRecommendationsBeyondTheChart() async throws {
        let fields = StudyInputs(gain: "5", size: "2")
        let page = try await StudyPlanner().plan(#require(fields.request))
        #expect(page.sizeCurve.upper == 10)
        #expect(page.sizePoints.last?.size == 10)
        #expect(page.rows.suffix(2).map(\.size) == [64, 148])
        #expect(page.rows.first { $0.size == 64 }?.power == page.powerSize.probability)
        #expect(page.rows.first { $0.size == 148 }?.success == page.successSize?.probability)
        #expect(page.report(.markdown).contains("| 64 | 80.1% | 66.7% |"))
    }

    @Test func incompleteAndInvalidFields() {
        var inputs = StudyInputs(gain: "5")
        for (field, path, text) in [
            (StudyInputs.Field.size, \StudyInputs.size, "3.5"), (.size, \.size, "1"),
            (.spread, \.spread, "0"), (.gainSpread, \.gainSpread, ""),
            (.gain, \.gain, "nan"), (.gain, \.gain, "-"), (.level, \.level, "inf"),
            (.target, \.target, "2.5"), (.target, \.target, "100"),
        ] {
            var edited = inputs
            edited[keyPath: path] = text
            #expect(edited.problem(field) != nil)
            #expect(edited.request == nil)
        }
        inputs.gainSpread = ""
        inputs.uncertain = false
        #expect(inputs.request != nil)
        #expect(inputs.request?.assumptions.gainSpread == nil)
    }

    @Test func reuseOnlyWhileRelevantInputsMatch() async throws {
        let planner = StudyPlanner()
        var fields = StudyInputs(gain: "5", uncertain: false)
        let first = try await planner.plan(#require(fields.request))
        fields.size = "65"
        let next = try await planner.plan(#require(fields.request))
        #expect(first.sizeCurve === next.sizeCurve)
        #expect(first.curves !== next.curves)
        #expect(next.sizePoints.filter { $0.size == 65 }.count == 1)
        let otherRows = first.rows.map(\.size).filter { $0 != 64 && $0 != 65 }
        #expect(otherRows == next.rows.map(\.size).filter { $0 != 64 && $0 != 65 })
        fields.target = "79"
        let target = try await planner.plan(#require(fields.request))
        #expect(next.curves === target.curves)
        #expect(next.sizeCurve === target.sizeCurve)
        fields.size = "400"
        let wider = try await planner.plan(#require(fields.request))
        #expect(target.sizeCurve !== wider.sizeCurve)
        fields.spread = "11"
        let changed = try await planner.plan(#require(fields.request))
        #expect(wider.sizeCurve !== changed.sizeCurve)
        #expect(wider.curves !== changed.curves)
    }

    @MainActor @Test func editsInvalidateCopyAndRejectLateResults() async throws {
        let session = StudySession()
        session.inputs = StudyInputs(gain: "5", uncertain: false)
        let original = session.revision
        await session.refresh(original)
        let page = try #require(session.page)
        session.inputs.gain = "6"
        #expect(session.page == nil)
        session.inputs.gain = "5"
        session.publish(page, revision: original)
        #expect(session.page == nil)
        let pending = Task { await session.refresh(session.revision) }
        pending.cancel()
        await pending.value
        #expect(session.page == nil)
        #expect(session.failure == nil)
    }
}
