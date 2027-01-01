import AxiotypicStatistics
import Foundation

enum StudyText {
    private static let locale = Locale(identifier: "en_US")

    static func count(_ n: Int) -> String { n.formatted(.number.locale(locale)) }

    static func amount(_ n: Double) -> String {
        n.formatted(.number.locale(locale).precision(.significantDigits(1...4)))
    }

    static func percent(_ p: Double) -> String {
        if p > 0 && p < 0.0005 { return "<0.1%" }
        if p < 1 && p >= 0.9995 { return ">99.9%" }
        return p.formatted(.percent.locale(locale).precision(.fractionLength(1)))
    }

    static func size(_ result: PlannedSize) -> String {
        if let size = result.size { return count(size) }
        return result.status == .outOfReach ? "No size" : "Over " + count(result.largestSize)
    }
}

struct Metric: Sendable {
    let label: String
    let value: String
    let detail: String
}

extension StudyPlan {
    private typealias Text = StudyText

    var targetLabel: String { Text.amount(request.targetPercent) + "%" }
    var sizeLabel: String { Text.count(request.size) + " " + assumptions.design.unit }
    var powerLabel: String { Text.percent(result.power) }
    var successLabel: String? { success.map(Text.percent) }

    var metrics: [Metric] {
        var values = [
            Metric(label: "Power", value: powerLabel, detail: "At a gain of \(Text.amount(assumptions.gain)) points")
        ]
        if let successLabel {
            values.append(
                Metric(label: "Probability of success", value: successLabel, detail: "Across plausible gains"))
        } else {
            values.append(
                Metric(
                    label: "Smallest detectable gain", value: Text.amount(smallestGain),
                    detail: "Points at \(targetLabel) power"))
        }
        values.append(
            Metric(
                label: "Size for \(targetLabel) power", value: Text.size(powerSize),
                detail: assumptions.design.unit))
        if let successSize {
            values.append(
                Metric(
                    label: "Size for \(targetLabel) success", value: Text.size(successSize),
                    detail: assumptions.design.unit))
        } else {
            values.append(
                Metric(
                    label: "Exaggeration", value: Text.amount(result.exaggeration) + "×",
                    detail: "Among significant estimates"))
        }
        return values
    }

    var notices: [String] {
        var messages: [String] = []
        if powerSize.status == .largestSizeTooSmall {
            messages.append(
                "Power stays below \(targetLabel) even at \(Text.count(powerSize.largestSize)) \(assumptions.design.unit)."
            )
        }
        if let size = successSize {
            switch size.status {
            case .found: break
            case .outOfReach:
                messages.append(
                    "No size reaches \(targetLabel) success. Only \(Text.percent(size.ceiling)) of plausible gains are positive."
                )
            case .largestSizeTooSmall:
                messages.append(
                    "The \(targetLabel) success target needs more than \(Text.count(size.largestSize)) \(assumptions.design.unit). The ceiling is \(Text.percent(size.ceiling))."
                )
            }
        }
        return messages
    }

    var estimateNote: String {
        let cutoff = Text.amount(result.criticalEstimate)
        var text = "Above \(cutoff) points counts as a gain"
        if assumptions.twoSided { text += " and below −\(cutoff) as a loss" }
        text += ". At the expected gain, \(Text.percent(curves.expected.gainChance)) of studies find a gain"
        if assumptions.twoSided { text += " and \(Text.percent(curves.expected.lossChance)) find a loss" }
        return text + ". Estimates use the planned spread for comparison."
    }

    var sizeNote: String {
        var text = "At \(sizeLabel), power is \(powerLabel)"
        if let successLabel { text += " and the probability of success is \(successLabel)" }
        return text + ". The target is \(targetLabel)."
    }

    var gainNote: String? {
        guard let successLabel else { return nil }
        return
            "The shaded area counts real gains detected by the test (\(successLabel)). \(Text.percent(curves.belowZero)) of plausible gains fall below zero."
    }

    var sensitivityNote: String {
        "With a standard deviation of \(Text.amount(1.2 * assumptions.spread)) instead of \(Text.amount(assumptions.spread)), power at the expected gain is \(Text.percent(curves.powerWithLargerSpread)) instead of \(powerLabel)."
    }

    var tableHeaders: [String] {
        [assumptions.design.unit.capitalizedFirst, "Power"] + (success == nil ? [] : ["Success"])
    }

    func cells(_ point: SizePoint) -> [String] {
        var row = [Text.count(point.size), Text.percent(point.power)]
        if let chance = point.success { row.append(Text.percent(chance)) }
        return row
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
