// Adapted from StudyDesigner.Core. Copyright (c) Indelvi Limited. MIT license.

import AxiotypicStatistics
import Foundation

enum StudyDesign: String, CaseIterable, Sendable {
    case twoGroups, paired, oneGroup, regression

    var name: String {
        switch self {
        case .twoGroups: "Two independent groups"
        case .paired: "Paired measurements"
        case .oneGroup: "One group"
        case .regression: "Regression"
        }
    }

    var unit: String {
        switch self {
        case .twoGroups: "people per group"
        case .paired: "pairs"
        case .oneGroup, .regression: "people"
        }
    }

    var spreadLabel: String {
        switch self {
        case .paired: "SD of differences"
        case .regression: "SD of outcome"
        default: "SD of scores"
        }
    }

    var testDesign: PlannedTTest.Design? {
        switch self {
        case .twoGroups: .twoSample
        case .paired: .paired
        case .oneGroup: .oneSample
        case .regression: nil
        }
    }
}

enum StudyClaim: String, CaseIterable, Sendable {
    case gainOnly, gainOrLoss
    var name: String { self == .gainOnly ? "Gain only" : "Gain or loss" }
}

// Keep incomplete edits as text. An empty field must never become zero or reuse its last valid value.
struct StudyInputs: Equatable, Sendable {
    enum Field: CaseIterable, Sendable {
        case gain, spread, gainSpread, level, size, target
    }

    var design = StudyDesign.twoGroups
    var regression: RegressionDesign?
    var claim = StudyClaim.gainOnly
    var gain = ""
    var spread = "10"
    var uncertain = true
    var gainSpread = "3"
    var level = "0.025"
    var size = "64"
    var target = "80"

    // Switching designs keeps the graph snapshot. Only regression uses it in a calculation.
    var availableDesigns: [StudyDesign] {
        StudyDesign.allCases.filter { $0 != .regression || regression != nil }
    }

    private func number(_ text: String) -> Double? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if Locale.current.decimalSeparator == "," { value = value.replacingOccurrences(of: ",", with: ".") }
        return Double(value)
    }

    static let minimumRegressionGain = 1e-9

    func points(for effect: Double) -> Double {
        guard let points = number(spread), (0.001...100_000).contains(points),
            (Self.minimumRegressionGain...100_000).contains(effect * points)
        else { return 10 }
        return points
    }

    func problem(_ field: Field) -> String? {
        switch field {
        case .gain, .spread, .gainSpread:
            if field == .gain && gain.isEmpty { return "Enter the gain you expect." }
            if field == .gainSpread && !uncertain { return nil }
            let text = field == .gain ? gain : field == .spread ? spread : gainSpread
            let smallGain = design == .regression && field != .spread
            let minimum = smallGain ? Self.minimumRegressionGain : 0.001
            guard let amount = number(text), (minimum...100_000).contains(amount) else {
                if smallGain { return "Enter 0.000000001 to 100,000 points." }
                return "Enter 0.001 to 100,000 points."
            }
        case .level:
            guard let value = number(level), (1e-6..<0.5).contains(value) else {
                return "Enter a level from 0.000001 to less than 0.5."
            }
        case .size:
            let minimum = design == .regression ? (regression?.adjusted.count ?? 0) + 4 : 2
            guard let value = number(size), (Double(minimum)...100_000).contains(value), value.rounded() == value else {
                return "Enter a whole number from \(minimum) to 100,000."
            }
        case .target:
            guard let value = number(target), value > 0, value <= 99.9 else {
                return "Enter a percentage above 0 and up to 99.9."
            }
            if let level = number(level), value / 100 <= level {
                return "The target must exceed the significance level."
            }
        }
        return nil
    }

    var request: PlanRequest? {
        guard design != .regression || regression != nil, Field.allCases.allSatisfy({ problem($0) == nil }),
            let gain = number(gain), let spread = number(spread), let size = number(size),
            let level = number(level), let target = number(target)
        else { return nil }
        let assumptions = Assumptions(
            design: design, regression: design == .regression ? regression : nil, claim: claim, gain: gain,
            spread: spread,
            gainSpread: uncertain ? number(gainSpread) : nil, level: level)
        return PlanRequest(assumptions: assumptions, size: Int(size), targetPercent: target)
    }
}

struct Assumptions: Equatable, Sendable {
    let design: StudyDesign
    let regression: RegressionDesign?
    let claim: StudyClaim
    let gain: Double
    let spread: Double
    let gainSpread: Double?
    let level: Double

    var twoSided: Bool { claim == .gainOrLoss }
    var gainLevel: Double { twoSided ? level / 2 : level }

    var smallestSize: Int { regression.map { $0.adjusted.count + 4 } ?? 2 }

    func test(spreadFactor: Double = 1, gainsOnly: Bool = false) throws -> StudyTest {
        let significance = gainsOnly ? gainLevel : level
        let both = twoSided && !gainsOnly
        if let regression {
            return .regression(
                RegressionTest(
                    spread: spread * spreadFactor * regression.spread,
                    adjusted: regression.adjusted.count, level: significance, twoSided: both))
        }
        guard let kind = design.testDesign else { throw AnalysisError.incompleteInputs }
        return .means(
            try PlannedTTest(
                kind, standardDeviation: spread * spreadFactor,
                alternative: both ? .twoSided : .greater, level: significance))
    }
}

struct PlanRequest: Equatable, Sendable {
    let assumptions: Assumptions
    let size: Int
    let targetPercent: Double
    var target: Double { targetPercent / 100 }
    static let limit = 1_000_000
}
