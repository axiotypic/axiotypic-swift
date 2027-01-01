import AxiotypicStatistics
import Foundation
import Testing

private struct Plans: Decodable {
    let cases: [Example]

    struct Example: Decodable {
        let name: String
        let inputs: Inputs
        let expected: Expected
    }

    struct Inputs: Decodable {
        let design, claim: String
        let level, gain, standardDeviation, targetPercent: Double
        let size: Int
        let gainStandardDeviation: Double?

        func form() throws -> StudyInputs {
            StudyInputs(
                design: try #require(StudyDesign(rawValue: design)), claim: try #require(StudyClaim(rawValue: claim)),
                gain: String(gain), spread: String(standardDeviation), uncertain: gainStandardDeviation != nil,
                gainSpread: gainStandardDeviation.map { String($0) } ?? "", level: String(level), size: String(size),
                target: String(targetPercent))
        }
    }

    struct Expected: Decodable {
        let power, criticalEstimate, wrongSignRate, smallestGain, powerWithLargerSpread, shareBelowZero: Double
        let probabilityOfSuccess: Double?
        let sizeForPower: Size
        let sizeForSuccess: Size?
    }

    struct Size: Decodable {
        let status: String
        let size: Int?
    }
}

let repository = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

struct StudyPageTests {
    @Test func sharedPlans() async throws {
        let path = repository.appendingPathComponent("test-data/axiotypic-dotnet/study-designer-plans.json")
        let plans = try JSONDecoder().decode(Plans.self, from: Data(contentsOf: path))
        let planner = StudyPlanner()
        #expect(!plans.cases.isEmpty)
        for example in plans.cases {
            let fields = try example.inputs.form()
            let request = try #require(fields.request)
            let page = try await planner.plan(request)
            try checkPage(page, example)
            try checkCharts(page, example)
        }
    }

    private func checkPage(_ page: StudyPlan, _ example: Plans.Example) throws {
        let expected = example.expected
        let unit = ["paired": "pairs", "oneGroup": "people", "twoGroups": "people per group"][example.inputs.design]
        #expect(page.assumptions.design.unit == unit)
        #expect(page.powerSize.size == expected.sizeForPower.size)
        #expect(page.successSize?.size == expected.sizeForSuccess?.size)
        #expect(page.sizePoints.map(\.size) == Set(page.sizePoints.map(\.size)).sorted())
        #expect(page.rows.map(\.size) == Set(page.rows.map(\.size)).sorted())
        #expect(page.sizePoints.last?.size == page.sizeCurve.upper)
        if let size = expected.sizeForSuccess?.size {
            let row = try #require(page.rows.first { $0.size == size })
            #expect(row.success == page.successSize?.probability)
        }
        if let size = expected.sizeForPower.size {
            let row = try #require(page.rows.first { $0.size == size })
            #expect(row.power == page.powerSize.probability)
        }
        let selected = try #require(page.rows.first { $0.size == example.inputs.size })
        #expect(abs(selected.power - expected.power) < 1e-9)
        #expect(page.powerLabel == StudyText.percent(expected.power))
        #expect(page.metrics.first?.value == page.powerLabel)
        #expect(page.cells(selected).count == page.tableHeaders.count)
        let reports = [page.report(.markdown), page.report(.html)]
        for report in reports {
            #expect(report.contains(page.sizeLabel))
            #expect(report.contains(page.powerLabel))
            for notice in page.notices {
                #expect(
                    report.contains(notice.replacingOccurrences(of: ">", with: report.hasPrefix("<") ? "&gt;" : ">")))
            }
        }
        if let success = expected.probabilityOfSuccess {
            let value = try #require(selected.success)
            #expect(abs(value - success) < 1e-9)
            #expect(page.metrics[1].value == StudyText.percent(success))
            #expect(page.tableHeaders.last == "Success")
            #expect(page.cells(selected).last == page.successLabel)
            #expect(reports.allSatisfy { $0.contains(StudyText.percent(success)) })
        } else {
            #expect(page.tableHeaders.count == 2)
            #expect(page.metrics[1].label == "Smallest detectable gain")
            #expect(page.metrics[1].value == StudyText.amount(expected.smallestGain))
            #expect(page.gainNote == nil)
            #expect(reports.allSatisfy { !$0.contains("success") && !$0.contains("assurance") })
        }
        let limits = [expected.sizeForPower.status, expected.sizeForSuccess?.status]
        #expect(page.notices.count == limits.compactMap { $0 }.filter { $0 != "found" }.count)
        if limits.contains("outOfReach") { #expect(page.notices.contains { $0.contains("No size") }) }
        if limits.contains("largestSizeTooSmall") { #expect(page.notices.contains { $0.contains("1,000,000") }) }
    }

    private func checkCharts(_ page: StudyPlan, _ example: Plans.Example) throws {
        let expected = example.expected
        let curves = page.curves
        let estimates = curves.expected
        #expect(abs(estimates.gainChance + estimates.lossChance - expected.power) < 1e-9)
        #expect(abs(estimates.lossChance - expected.power * expected.wrongSignRate) < 1e-9)
        #expect(abs(curves.belowZero - expected.shareBelowZero) < 1e-9)
        #expect(abs(page.result.criticalEstimate - expected.criticalEstimate) < 1e-9 * expected.criticalEstimate)
        let point = try #require(curves.sensitivity.first { $0.gain == example.inputs.gain })
        #expect(abs(point.planned - expected.power) < 1e-9)
        #expect(abs(point.higher - expected.powerWithLargerSpread) < 1e-9)
        for curve in [curves.baseline, estimates] {
            #expect(curve.gains == curve.density.filter { $0.x >= page.result.criticalEstimate })
            let losses =
                example.inputs.claim == "gainOnly" ? [] : curve.density.filter { $0.x <= -page.result.criticalEstimate }
            #expect(curve.losses == losses)
        }
        if let success = expected.probabilityOfSuccess {
            #expect(curves.found.allSatisfy { $0.x >= 0 })
            // The chart stops 3.4 SD from the mean. Each omitted normal tail is under 0.00034.
            #expect(abs(area(curves.found) - success) < 0.001, "\(example.name)")
        } else {
            #expect(curves.plausible.isEmpty && curves.found.isEmpty)
        }
    }

    private func area(_ points: [Point]) -> Double {
        zip(points, points.dropFirst()).reduce(0) { sum, segment in
            let (a, b) = segment
            return sum + (b.x - a.x) * (a.y + b.y) / 2
        }
    }

    @Test func narrowPeaksStayVisibleInLargeStudies() async throws {
        let fields = StudyInputs(gain: "50", gainSpread: "100", size: "100000")
        let page = try await StudyPlanner().plan(#require(fields.request))
        #expect(abs(area(page.curves.expected.density) - 1) < 0.001)
        let success = try #require(page.success)
        #expect(abs(area(page.curves.found) - success) < 0.001)
    }
}
