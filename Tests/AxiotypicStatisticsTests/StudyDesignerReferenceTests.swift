import AxiotypicStatistics
import Foundation
import Testing

private struct StudyPlans: Decodable {
    let limits: Limits
    let comparison: [String: Comparison]
    let cases: [Example]

    struct Limits: Decodable {
        let smallestSize, largestSize: Int
    }

    struct Example: Decodable {
        let name: String
        let inputs: Inputs
        let expected: Expected
    }

    struct Inputs: Decodable {
        enum Design: String, Decodable { case oneGroup, paired, twoGroups }
        enum Claim: String, Decodable { case gainOnly, gainOrLoss }
        let design: Design
        let claim: Claim
        let size: Int
        let gain, standardDeviation, level, targetPercent: Double
        let gainStandardDeviation: Double?

        func test(spread: Double) throws -> PlannedTTest {
            let kind: PlannedTTest.Design =
                switch design {
                case .oneGroup: .oneSample
                case .paired: .paired
                case .twoGroups: .twoSample
                }
            return try PlannedTTest(
                kind, standardDeviation: spread, alternative: claim == .gainOnly ? .greater : .twoSided, level: level)
        }
    }

    struct Expected: Decodable {
        let standardError, degreesOfFreedom, criticalEstimate: Double
        let power, wrongSignRate, exaggeration, smallestGain, powerWithLargerSpread: Double
        let probabilityOfSuccess: Double?
        let shareBelowZero: Double
        let sizeForPower: Size
        let sizeForSuccess: Size?
    }

    struct Size: Decodable {
        let status: String
        let size: Int?
        let probability, ceiling: Double
        let probabilityOneSmaller: Double?
    }

    enum Comparison: Decodable {
        case exact
        case absolute(Double)
        case relative(Double)

        init(from decoder: any Decoder) throws {
            let value = try decoder.singleValueContainer()
            if (try? value.decode(String.self)) == "exact" {
                self = .exact
                return
            }
            let rule = try value.decode([String: Double].self)
            if let tolerance = rule["absolute"] {
                self = .absolute(tolerance)
            } else if let tolerance = rule["relative"] {
                self = .relative(tolerance)
            } else {
                throw DecodingError.dataCorruptedError(in: value, debugDescription: "Unknown comparison rule")
            }
        }

        func tolerance(_ expected: Double) -> Double {
            switch self {
            case .exact: 0
            case .absolute(let value): value
            case .relative(let value): value * abs(expected)
            }
        }
    }
}

struct StudyDesignerReferenceTests {
    @Test func matchesSharedPlans() throws {
        let plans: StudyPlans = try loadReference("study-designer-plans.json")
        #expect(plans.cases.count == 16)
        for example in plans.cases {
            try check(example, in: plans)
        }
    }

    private func check(_ example: StudyPlans.Example, in plans: StudyPlans) throws {
        let inputs = example.inputs
        let expected = example.expected
        let target = inputs.targetPercent / 100
        let limit = plans.limits.largestSize
        let test = try inputs.test(spread: inputs.standardDeviation)
        let result = try test.result(size: inputs.size, effect: inputs.gain)

        func compare(_ field: String, _ actual: Double?, _ reference: Double?) throws {
            let rule = try #require(plans.comparison[field])
            if let actual, let reference {
                #expect(
                    abs(actual - reference) <= rule.tolerance(reference),
                    "\(example.name), \(field): expected \(reference), got \(actual)")
            } else {
                #expect(actual == reference, "\(example.name), \(field)")
            }
        }

        func checkSize(
            _ plan: PlannedSize, _ reference: StudyPlans.Size, _ probability: (Int) throws -> Double
        ) throws {
            let status =
                switch plan.status {
                case .found: "found"
                case .outOfReach: "outOfReach"
                case .largestSizeTooSmall: "largestSizeTooSmall"
                }
            #expect(status == reference.status, "\(example.name)")
            #expect(plan.size == reference.size, "\(example.name)")
            try compare("sizeFor*.ceiling", plan.ceiling, reference.ceiling)
            try compare("sizeFor*.probability", plan.probability, reference.probability)
            var previous: Double?
            if let size = plan.size {
                #expect(plan.probability >= target)
                if size > plans.limits.smallestSize {
                    let before = try probability(size - 1)
                    #expect(before < target, "\(example.name)")
                    previous = before
                }
            } else {
                #expect(plan.probability < target)
            }
            try compare("sizeFor*.probabilityOneSmaller", previous, reference.probabilityOneSmaller)
        }

        try compare("standardError", result.standardError, expected.standardError)
        try compare("degreesOfFreedom", result.degreesOfFreedom, expected.degreesOfFreedom)
        try compare("criticalEstimate", result.criticalEstimate, expected.criticalEstimate)
        try compare("power", result.power, expected.power)
        try compare("wrongSignRate", result.wrongSignRate, expected.wrongSignRate)
        try compare("exaggeration", result.exaggeration, expected.exaggeration)
        try compare("smallestGain", test.findEffect(size: inputs.size, target: target), expected.smallestGain)
        let wider = try inputs.test(spread: 1.2 * inputs.standardDeviation)
        try compare(
            "powerWithLargerSpread", wider.power(size: inputs.size, effect: inputs.gain),
            expected.powerWithLargerSpread)
        let power = try test.findSize(target: target, effect: inputs.gain, largestSize: limit)
        try checkSize(power, expected.sizeForPower) { try test.power(size: $0, effect: inputs.gain) }

        let gains = try inputs.gainStandardDeviation.map {
            try NormalDistribution(mean: inputs.gain, standardDeviation: $0)
        }
        let chance = try gains.map { try test.probabilityOfSuccess(size: inputs.size, effects: $0) }
        try compare("probabilityOfSuccess", chance, expected.probabilityOfSuccess)
        try compare("shareBelowZero", gains?.cumulativeProbability(0) ?? 0, expected.shareBelowZero)
        if let gains {
            let reference = try #require(expected.sizeForSuccess)
            let success = try test.findSize(target: target, effects: gains, largestSize: limit)
            try checkSize(success, reference) { try test.probabilityOfSuccess(size: $0, effects: gains) }
        } else {
            #expect(expected.sizeForSuccess == nil)
        }
    }
}
