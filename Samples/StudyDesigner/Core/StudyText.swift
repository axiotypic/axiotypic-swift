import AxiotypicStatistics
import Foundation

enum StudyText {
    private static let locale = Locale(identifier: "en_US")

    static func count(_ n: Int) -> String { n.formatted(.number.locale(locale)) }

    // Rounding an input like 0.49999 to four digits would give an invalid test level.
    static func entered(_ n: Double) -> String {
        n.formatted(.number.locale(locale).precision(.significantDigits(1...17)))
    }

    static func points(_ n: Double) -> String { entered(n) + (n == 1 ? " point" : " points") }

    static func amount(_ n: Double) -> String {
        n.formatted(.number.locale(locale).precision(.significantDigits(1...4)))
    }

    static func percent(_ p: Double) -> String {
        if p > 0 && p < 0.0005 { return "<0.1%" }
        if p < 1 && p >= 0.9995 { return ">99.9%" }
        return p.formatted(
            .percent.locale(locale).precision(.fractionLength(1)).rounded(rule: .toNearestOrAwayFromZero))
    }

    // Show enough digits to distinguish a nearby ceiling from the target.
    static func ceiling(_ p: Double, targetPercent: Double) -> String {
        let gap = abs(p - targetPercent / 100)
        if gap == 0 { return entered(targetPercent) + "%" }
        guard gap <= 0.0005 else { return percent(p) }
        let digits = min(15, max(2, Int(ceil(-log10(gap * 100)))))
        return p.formatted(.percent.locale(locale).precision(.fractionLength(1...digits)))
    }

    static func size(_ result: StudySize) -> String {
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

    var targetLabel: String { Text.entered(request.targetPercent) + "%" }
    var ceilingLabel: String? { successSize.map { Text.ceiling($0.ceiling, targetPercent: request.targetPercent) } }
    var sizeLabel: String { Text.count(request.size) + " " + assumptions.design.unit }
    var powerLabel: String { Text.percent(result.power) }
    var successLabel: String? { success.map(Text.percent) }

    var metrics: [Metric] {
        var values = [
            Metric(label: "Power", value: powerLabel, detail: "At a gain of \(Text.points(assumptions.gain))")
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
        if let size = successSize, let ceilingLabel {
            switch size.status {
            case .found: break
            case .outOfReach:
                messages.append(
                    "No size reaches \(targetLabel) success. Only \(ceilingLabel) of plausible gains are positive."
                )
            case .largestSizeTooSmall:
                messages.append(
                    "The \(targetLabel) success target needs more than \(Text.count(size.largestSize)) \(assumptions.design.unit). The ceiling is \(ceilingLabel)."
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
        text += ". With no true difference, \(Text.percent(assumptions.level)) find a significant result."
        if assumptions.regression != nil {
            return text
                + " Power accounts for how much the cause varies across studies. The chart uses the planned standard error to show estimates in points."
        }
        return text + " Estimates are scaled to the planned spread."
    }

    var sizeNote: String {
        var text = "At \(sizeLabel), power is \(powerLabel)"
        if let successLabel { text += " and the probability of success is \(successLabel)" }
        text += "."
        if let needed = (successSize ?? powerSize).size {
            let measure = successSize == nil ? "Power" : "Success"
            text += " \(measure) first reaches \(targetLabel) at \(Text.count(needed)) \(assumptions.design.unit)."
        } else {
            text += " The target is \(targetLabel)."
        }
        if let ceilingLabel { text += " The ceiling for success is \(ceilingLabel)." }
        return text
    }

    var gainNote: String? {
        guard let successLabel else { return nil }
        return
            "The shaded area counts real gains detected by the test (\(successLabel)). \(Text.percent(curves.belowZero)) of plausible gains fall below zero."
    }

    var sensitivityNote: String {
        "With a standard deviation of \(Text.amount(1.2 * assumptions.spread)) instead of \(Text.entered(assumptions.spread)), power at the expected gain is \(Text.percent(curves.powerWithLargerSpread)) instead of \(powerLabel)."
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
