import AxiotypicStatistics
import Foundation

enum ReportFormat {
    case markdown, html

    private func escape(_ text: String) -> String {
        guard self == .html else { return text }
        return text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }

    func heading(_ title: String, level: Int = 2) -> String {
        self == .html ? "<h\(level)>\(escape(title))</h\(level)>" : String(repeating: "#", count: level) + " " + title
    }

    func paragraph(_ text: String) -> String { self == .html ? "<p>\(escape(text))</p>" : text }

    func table(_ headers: [String], _ rows: [[String]]) -> String {
        switch self {
        case .markdown:
            let separator = Array(repeating: "---", count: headers.count)
            return ([headers, separator] + rows).map { "| " + $0.joined(separator: " | ") + " |" }.joined(
                separator: "\n")
        case .html:
            func row(_ values: [String], tag: String) -> String {
                "<tr>" + values.map { "<\(tag)>\(escape($0))</\(tag)>" }.joined() + "</tr>"
            }
            let body = rows.map { row($0, tag: "td") }.joined(separator: "\n")
            return "<table><thead>\(row(headers, tag: "th"))</thead><tbody>\(body)</tbody></table>"
        }
    }
}

extension StudyPlan {
    var details: [[String]] {
        [
            ["Standard error", StudyText.amount(result.standardError)],
            ["Degrees of freedom", StudyText.count(Int(result.degreesOfFreedom))],
            ["Critical estimate", StudyText.amount(result.criticalEstimate)],
            ["Wrong-sign rate", StudyText.percent(result.wrongSignRate)],
            ["Exaggeration", StudyText.amount(result.exaggeration) + "×"],
            ["Smallest detectable gain", StudyText.amount(smallestGain)],
        ]
    }

    func report(_ format: ReportFormat) -> String {
        let a = assumptions
        var inputs = [
            ["Design", a.design.name], ["Claim", a.claim.name],
            ["Expected gain", StudyText.points(a.gain)],
            [a.design.spreadLabel, StudyText.points(a.spread)],
            ["SD of plausible gains", a.gainSpread.map(StudyText.points) ?? "Fixed gain"],
            ["Significance level", StudyText.entered(a.level)], ["Planned size", sizeLabel], ["Target", targetLabel],
        ]
        if let regression = a.regression {
            inputs.append([
                "Spread of the coefficient", "\(StudyText.entered(regression.spread)) times the SD of the outcome",
            ])
        }
        var sections = [
            format.heading(success == nil ? "Power and detectable gain" : "Power and assurance", level: 1),
            format.table(["Assumption", "Value"], inputs), format.heading("Results"),
        ]
        if let regression = a.regression {
            let description = regression.explanation
            let text =
                format == .html
                ? description
                : description.replacingOccurrences(of: "&", with: "&amp;")
                    .replacingOccurrences(of: "<", with: "&lt;")
                    .replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "[", with: "\\[")
                    .replacingOccurrences(of: "*", with: "\\*")
                    .replacingOccurrences(of: "_", with: "\\_")
                    .replacingOccurrences(of: "`", with: "\\`")
            sections.insert(format.paragraph(text), at: 1)
        }
        sections += notices.map(format.paragraph)
        sections.append(format.table(["Result", "Value", "Note"], metrics.map { [$0.label, $0.value, $0.detail] }))
        sections.append(format.table(["Test details", "Value"], details))
        sections += [estimateNote, sizeNote, gainNote, sensitivityNote].compactMap { $0 }.map(format.paragraph)
        sections.append(format.heading("Chances by size"))
        sections.append(format.table(tableHeaders, rows.map(cells)))
        return sections.joined(separator: "\n\n")
    }

    // Use unrounded inputs and the installed package's public API. The output
    // labels and values also let the tests run the program and compare it with the page.
    var code: String {
        let a = assumptions
        let setup: String
        let sizeType: String
        if let regression = a.regression {
            setup = """
                // Include Samples/StudyDesigner/Core/RegressionTest.swift in this target.
                // \(regression.explanation)
                let test = RegressionTest(spread: \(a.spread) * \(regression.spread),
                    adjusted: \(regression.adjusted.count), level: \(a.level), twoSided: \(a.twoSided))
                """
            sizeType = "StudySize"
        } else if let design = a.design.testDesign {
            setup = """
                let test = try PlannedTTest(
                    .\(design), standardDeviation: \(a.spread),
                    alternative: .\(a.twoSided ? "twoSided" : "greater"), level: \(a.level))
                """
            sizeType = "PlannedSize"
        } else {
            return ""
        }
        var swift = """
            import AxiotypicStatistics

            \(setup)
            let size = \(request.size)
            let gain = \(a.gain)
            let target = \(request.target)
            let result = try test.result(size: size, effect: gain)
            print("Power", result.power)
            print("Wrong-sign rate", result.wrongSignRate)
            print("Exaggeration", result.exaggeration)
            print("Smallest detectable gain", try test.findEffect(size: size, target: target))

            func describe(_ plan: \(sizeType)) -> String {
                if let size = plan.size { return String(size) }
                if plan.status == .outOfReach { return "Out of reach" }
                return "Over " + String(plan.largestSize)
            }

            let power = try test.findSize(target: target, effect: gain)
            print("Size for power", describe(power))
            """
        if let spread = a.gainSpread {
            swift += """


                let gains = try NormalDistribution(mean: gain, standardDeviation: \(spread))
                let success = try test.probabilityOfSuccess(size: size, effects: gains)
                let needed = try test.findSize(target: target, effects: gains)
                print("Probability of success", success)
                print("Size for success", describe(needed))
                print("Ceiling", needed.ceiling)
                """
        }
        return swift
    }
}
