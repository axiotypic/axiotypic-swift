import AxiotypicStatistics
import Foundation
import Testing

struct GraphPlanTests {
    private struct Cases: Decodable {
        let analyses: [Example]
        let tolerances: Tolerances
        struct Example: Decodable {
            let name: String
            let study: SavedStudy
            let plans: [Plan]?
        }
        struct Tolerances: Decodable {
            let gain, standardDeviation, gainStandardDeviation, spread, level, targetPercent: Double
            let standardError, criticalEstimate, smallestGain, power, success, ceiling: Double
        }
        struct Plan: Decodable {
            let before: Before
            let inputs: Inputs?
            let results: Results?
        }
        struct Before: Decodable {
            let standardDeviation: Double?
            let gainIsUncertain: Bool
            let claim: String
            let level: Double
        }
        struct Inputs: Decodable {
            let cause, outcome, claim, analysis: String
            let adjusted: [String]
            let lowersOutcome, gainIsUncertain: Bool
            let spread, gain, standardDeviation, gainStandardDeviation, level, targetPercent: Double
            let people: Int
        }
        struct Results: Decodable {
            let degreesOfFreedom, standardError, criticalEstimate, smallestGain, power: Double
            let success: Double?
            let sizeForPower: Size
            let sizeForSuccess: Size?
        }
        struct Size: Decodable {
            let status: String
            let size: Int?
            let ceiling: Double?
        }
    }

    @Test func sharedTransfers() async throws {
        let cases: Cases = try readStudyCases("study-designer-graphs")
        let tolerance = cases.tolerances
        let analyst = CausalAnalyst()
        let planner = StudyPlanner()
        var count = 0
        for example in cases.analyses {
            guard let plans = example.plans else { continue }
            let inputs = try GraphFile.read(JSONEncoder().encode(example.study)).inputs
            let analysis = try await analyst.analyze(inputs)
            for plan in plans {
                count += 1
                let before = plan.before
                let previous = StudyInputs(
                    claim: try #require(StudyClaim(rawValue: before.claim)),
                    spread: before.standardDeviation.map { String($0) } ?? "", uncertain: before.gainIsUncertain,
                    level: String(before.level))
                let transfer = analysis.plan(from: previous)
                guard let expected = plan.inputs, let results = plan.results else {
                    #expect(plan.inputs == nil && plan.results == nil)
                    #expect(transfer == nil, "\(example.name)")
                    continue
                }
                let form = try #require(transfer)
                let request = try #require(form.request)
                let a = request.assumptions
                let regression = try #require(a.regression)
                #expect(a.design == .regression && expected.analysis == "pValue")
                #expect(regression.cause == expected.cause && regression.outcome == expected.outcome)
                #expect(regression.adjusted == expected.adjusted)
                #expect(regression.lowersOutcome == expected.lowersOutcome)
                #expect(abs(regression.spread - expected.spread) <= tolerance.spread)
                #expect(abs(a.spread - expected.standardDeviation) <= tolerance.standardDeviation)
                #expect(abs(a.gain - expected.gain) <= tolerance.gain)
                #expect(form.uncertain == expected.gainIsUncertain)
                let gainSD = try #require(Double(form.gainSpread))
                #expect(abs(gainSD - expected.gainStandardDeviation) <= tolerance.gainStandardDeviation)
                #expect(a.gainSpread == (form.uncertain ? gainSD : nil))
                #expect(a.claim.rawValue == expected.claim)
                #expect(abs(a.level - expected.level) <= tolerance.level)
                #expect(request.size == expected.people)
                #expect(abs(request.targetPercent - expected.targetPercent) <= tolerance.targetPercent)

                let page = try await planner.plan(request)
                let result = page.result
                #expect(result.degreesOfFreedom == results.degreesOfFreedom)
                #expect(abs(result.standardError - results.standardError) <= tolerance.standardError)
                #expect(abs(result.criticalEstimate - results.criticalEstimate) <= tolerance.criticalEstimate)
                #expect(abs(page.smallestGain - results.smallestGain) <= tolerance.smallestGain)
                #expect(abs(result.power - results.power) <= tolerance.power)
                #expect(abs(page.curves.expected.gainChance - result.power) <= tolerance.power)
                #expect(page.sizeCurve.points.first?.size == regression.adjusted.count + 4)
                #expect(page.powerSize.size == results.sizeForPower.size)
                #expect(String(describing: page.powerSize.status) == results.sizeForPower.status)
                if let success = results.success, let size = results.sizeForSuccess {
                    let actual = try #require(page.successSize)
                    #expect(abs(try #require(page.success) - success) <= tolerance.success, "\(example.name)")
                    #expect(abs(actual.ceiling - (try #require(size.ceiling))) <= tolerance.ceiling)
                    #expect(actual.size == size.size)
                    #expect(String(describing: actual.status) == size.status)
                } else {
                    #expect(page.success == nil && page.successSize == nil)
                    #expect(page.curves.found.isEmpty)
                }
                for format in [ReportFormat.markdown, .html] {
                    let report = page.report(format)
                    #expect(report.contains(expected.lowersOutcome ? "a decrease" : "an increase"))
                    #expect(report.contains(regression.outcome))
                }
            }
        }
        #expect(count == 10)
    }

    @Test func switchingDesignsKeepsTheGraphAndSharesTheLatestValues() async throws {
        var form = StudyInputs(
            design: .paired, claim: .gainOrLoss, gain: "6", spread: "15", uncertain: false, level: "0.05", size: "77",
            target: "90")
        #expect(form.availableDesigns == [.twoGroups, .paired, .oneGroup])
        let tutoring = try await CausalAnalyst().analyze(.tutoring())
        form = try #require(tutoring.plan(from: form))
        let regression = try #require(form.regression)
        #expect(form.availableDesigns == [.twoGroups, .paired, .oneGroup, .regression])
        #expect(form.claim == .gainOnly && form.level == "0.025")
        #expect(form.request?.size == 150 && form.request?.targetPercent == 80)
        form.design = .paired
        let paired = try #require(form.request)
        #expect(paired.assumptions.regression == nil)
        #expect(paired.assumptions.gain == 3 && paired.assumptions.spread == 15)
        #expect(paired.assumptions.gainSpread == nil)
        form.gain = "4"
        form.spread = "12"
        form.uncertain = true
        form.gainSpread = "1.5"
        form.claim = .gainOrLoss
        form.level = "0.05"
        form.size = "180"
        form.target = "85"
        form.design = .regression
        let returned = try #require(form.request)
        #expect(returned.assumptions.regression == regression)
        #expect(returned.assumptions.gain == 4 && returned.assumptions.spread == 12)
        #expect(returned.assumptions.gainSpread == 1.5 && returned.assumptions.claim == .gainOrLoss)
        #expect(returned.assumptions.level == 0.05 && returned.size == 180 && returned.targetPercent == 85)
        form.size = ""
        form.design = .twoGroups
        #expect(form.request == nil && form.size.isEmpty)
        form.design = .regression
        #expect(form.request == nil && form.regression == regression)
    }

    // Independent SciPy values from StudyDesigner.Core.Tests/StudyPlannerTests.cs.
    @Test func regressionAfterEditingTheSizeAndClaim() async throws {
        let analysis = try await CausalAnalyst().analyze(.tutoring())
        var form = try #require(analysis.plan(from: StudyInputs()))
        let planner = StudyPlanner()
        let original = try await planner.plan(#require(form.request))
        #expect(abs(original.result.exaggeration - 1.08900090963205) < 1e-9)
        #expect(abs(original.curves.powerWithLargerSpread - 0.7084082817719584) < 1e-9)
        #expect(original.report(.markdown).contains("Spread of the coefficient"))
        form.size = "12"
        let small = try await planner.plan(#require(form.request))
        #expect(abs(small.result.power - 0.0974730149348409) < 1e-9)
        #expect(abs(small.result.exaggeration - 3.1284813229573847) < 1e-9)
        #expect(abs(try #require(small.success) - 0.10868495082086084) < 1e-9)
        form.claim = .gainOrLoss
        let both = try await planner.plan(#require(form.request))
        #expect(abs(both.result.power - 0.05727006063062786) < 1e-9)
        let curve = both.curves.expected
        #expect(abs(curve.gainChance + curve.lossChance - both.result.power) < 1e-12)
        #expect(abs(curve.lossChance / both.result.power - both.result.wrongSignRate) < 1e-12)
    }

    @Test func smallRegressionWithAStrictThreshold() throws {
        // For four people, average the noncentral t tail over a chi variable with
        // three degrees of freedom. SciPy gives 0.91055735245429 at a shift of 1,000.
        let test = RegressionTest(spread: 1, adjusted: 0, level: 1e-6)
        #expect(abs(try test.power(size: 4, effect: 0) - test.level) < 1e-12)
        #expect(abs(try test.power(size: 4, effect: 1000) - 0.91055735245429) < 1e-9)
        #expect(try test.findSize(target: 0.915, effect: 1000).size == 5)
        #expect(abs(try test.power(size: 5, effect: 1000) - 0.999976465830177) < 1e-9)
        #expect(try test.findSize(target: 0.92, effect: 1000).size == 5)
        let rule = try test.statistic(size: 4)
        #expect(abs(rule.density(rule.limit, shift: 1000) - 0.000303578098816) < 1e-12)
    }

    @Test func successWithAWideRangeOfGains() throws {
        // With two degrees of freedom, the squared denominator of the t statistic
        // is exponential with mean one. Integrating its CDF over the normal error,
        // the variation of the cause and the positive gains gives this probability.
        let test = RegressionTest(spread: 1, adjusted: 0)
        let gains = try NormalDistribution(mean: 1, standardDeviation: 1000)
        let success = try test.probabilityOfSuccess(size: 4, effects: gains)
        #expect(abs(success - 0.49918092270643427) < 1e-9)
    }

    @Test func cachedPlanPreservesTheSelectedSpelling() async throws {
        let analyst = CausalAnalyst()
        let planner = StudyPlanner()
        for name in ["Caf\u{e9}", "Cafe\u{301}"] {
            let inputs = try CausalInputs.tutoring().applying(.rename(3, name))
            let analysis = try await analyst.analyze(inputs)
            let request = try #require(analysis.plan(from: StudyInputs(uncertain: false))?.request)
            let page = try await planner.plan(request)
            let design = try #require(page.assumptions.regression)
            #expect(design.cause.utf8.elementsEqual(name.utf8))
        }
    }

    @Test func keepsPointsOnlyWhenTheGainFits() async throws {
        let graph = try GraphFile.read(Data("dag { P [adjusted] T [e] Y [o] P -> {T Y} T -> Y }".utf8)).inputs
            .applying(.effect(0, 1, 0.8)).applying(.effect(0, 2, -0.8)).applying(.effect(1, 2, 1.2))
        let analysis = try await CausalAnalyst().analyze(graph)
        let fallback = try #require(analysis.plan(from: StudyInputs(spread: "90000"))?.request)
        #expect(fallback.assumptions.gain == 12 && fallback.assumptions.spread == 10)
        let kept = try #require(analysis.plan(from: StudyInputs(spread: "80000"))?.request)
        #expect(kept.assumptions.gain == 96000 && kept.assumptions.spread == 80000)
    }

    @Test func transfersOnlyTheSelectedAdjustment() async throws {
        let analyst = CausalAnalyst()
        let graph = try CausalInputs.tutoring()
        let gradeOnly = try graph.applying(.adjust(1, false))
        let analysis = try await analyst.analyze(gradeOnly)
        let plan = try #require(analysis.plan(from: StudyInputs()))
        #expect(plan.regression?.adjusted == ["Prior grade"])
        #expect(analysis.current.peopleNeeded == 178)
        #expect(analysis.best?.peopleNeeded == 132)
        let invalid = try await analyst.analyze(gradeOnly.applying(.adjust(0, false)))
        #expect(invalid.plan(from: plan) == nil)
    }

    @Test func smallGainAndMinimumSize() async throws {
        let analyst = CausalAnalyst()
        let graph = try GraphFile.read(Data("dag { T [e] Y [o] T -> Y }".utf8)).inputs
        let threshold = try await analyst.analyze(graph.applying(.effect(0, 1, 1e-9)))
        #expect(threshold.plan(from: StudyInputs()) == nil)
        let small = try await analyst.analyze(graph.applying(.effect(0, 1, -1.2345678e-9)))
        var form = try #require(small.plan(from: StudyInputs(spread: "0.001")))
        let request = try #require(form.request)
        #expect(request.assumptions.spread == 10)
        #expect(request.assumptions.gain == 1.23457e-8)
        #expect(request.assumptions.regression?.lowersOutcome == true)
        form.size = "3"
        #expect(form.request == nil)
        form.size = "4"
        #expect(form.request != nil)
        form.design = .oneGroup
        #expect(form.request == nil)
    }
}
