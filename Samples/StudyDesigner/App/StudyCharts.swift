import AxiotypicStatistics
import Charts
import SwiftUI

struct StudyCharts: View {
    let page: StudyPlan
    private var curves: StudyCurves { page.curves }
    private let dashed = StrokeStyle(lineWidth: 2, dash: [6, 4])
    private let dotted = StrokeStyle(lineWidth: 2, dash: [2, 3])
    private let ceilingStyle = StrokeStyle(lineWidth: 1.5, dash: [10, 3, 2, 3])

    var body: some View {
        panel("Estimates", note: page.estimateNote) {
            Chart {
                tails(curves.baseline, name: "No gain", color: .secondary)
                tails(curves.expected, name: "Expected gain", color: .indigo)
                line(curves.baseline.density, name: "No gain", color: .secondary, style: dashed)
                line(curves.expected.density, name: "Expected gain", color: .indigo)
                cutoff(page.result.criticalEstimate)
                if page.assumptions.twoSided { cutoff(-page.result.criticalEstimate) }
            }
            .chartXAxisLabel("Scaled estimate in points")
            .accessibilityLabel("Estimate distributions")
            .chartYAxisLabel("Density")
            .frame(height: 215)
            key("No gain", color: .secondary, style: dashed)
            key("Expected gain", color: .indigo)
        }
        panel("Chance by size", note: page.sizeNote) {
            sizes.frame(height: 215).accessibilityLabel("Chances by study size")
            key("Power", color: .indigo)
            if page.success != nil { key("Probability of success", color: .teal, style: dashed) }
            key("Target of \(page.targetLabel)", color: .secondary, style: dotted)
            if let ceiling = page.ceilingLabel {
                key("Success ceiling of \(ceiling)", color: .teal, style: ceilingStyle)
            }
        }
        if let note = page.gainNote {
            panel("Plausible gains", note: note) {
                Chart {
                    area(curves.found, name: "Gains detected", color: .teal)
                    line(curves.plausible, name: "Plausible gains", color: .teal)
                    if let first = curves.plausible.first, first.x <= 0 { cutoff(0) }
                }
                .chartXAxisLabel("True gain in points")
                .chartYAxisLabel("Density")
                .accessibilityLabel("Gain distribution and chance of success")
                .frame(height: 215)
            }
        }
        panel("How spread affects power", note: page.sensitivityNote) {
            Chart {
                sensitivity(\.lower, name: "Smaller SD", color: .teal, style: dashed)
                sensitivity(\.planned, name: "Planned SD", color: .indigo, style: StrokeStyle(lineWidth: 2))
                sensitivity(\.higher, name: "Larger SD", color: .orange, style: dotted)
                cutoff(page.assumptions.gain)
            }
            .chanceAxis()
            .accessibilityLabel("Power for three standard deviations")
            .chartXAxisLabel("True gain in points")
            .frame(height: 215)
            let sd = page.assumptions.spread
            key("Smaller SD (\(StudyText.amount(sd * 0.8)))", color: .teal, style: dashed)
            key("Planned SD (\(StudyText.entered(sd)))", color: .indigo)
            key("Larger SD (\(StudyText.amount(sd * 1.2)))", color: .orange, style: dotted)
        }
    }

    private var sizes: some View {
        let points = page.sizePoints
        let needed = page.successSize ?? page.powerSize
        return Chart {
            LinePlot(points, x: .value("Size", \.size), y: .value("Power", \.power), series: .value("Chance", "Power"))
                .foregroundStyle(.indigo)
            if let chance = page.success {
                let success = points.compactMap { point in point.success.map { (size: point.size, value: $0) } }
                LinePlot(
                    success, x: .value("Size", \.size), y: .value("Success", \.value),
                    series: .value("Chance", "Success")
                )
                .foregroundStyle(.teal)
                .lineStyle(dashed)
                PointMark(x: .value("Size", page.request.size), y: .value("Success", chance))
                    .foregroundStyle(.teal)
                    .symbol(.diamond)
            }
            if let success = page.successSize {
                RuleMark(y: .value("Success ceiling", success.ceiling))
                    .lineStyle(ceilingStyle)
                    .foregroundStyle(.teal)
            }
            RuleMark(y: .value("Target", page.request.target))
                .lineStyle(dotted)
                .foregroundStyle(.secondary)
            RuleMark(x: .value("Selected size", page.request.size))
                .foregroundStyle(.secondary)
            PointMark(x: .value("Size", page.request.size), y: .value("Power", page.result.power))
                .foregroundStyle(.indigo)
            if let size = needed.size, size != page.request.size, size <= page.sizeCurve.upper {
                PointMark(x: .value("Size needed", size), y: .value("Chance", needed.probability))
                    .foregroundStyle(page.successSize == nil ? Color.indigo : .teal)
                    .symbol(.square)
            }
        }
        .chanceAxis()
        .chartXAxisLabel(page.tableHeaders[0])
    }

    private func sensitivity(
        _ path: KeyPath<Sensitivity, Double>, name: String, color: Color, style: StrokeStyle
    ) -> some ChartContent {
        LinePlot(curves.sensitivity, x: .value("Gain", \.gain), y: .value(name, path), series: .value("Spread", name))
            .foregroundStyle(color)
            .lineStyle(style)
    }

    private func cutoff(_ value: Double) -> some ChartContent {
        RuleMark(x: .value("Reference", value)).foregroundStyle(.secondary).lineStyle(dotted)
    }

    @ChartContentBuilder private func tails(_ curve: EstimateCurve, name: String, color: Color) -> some ChartContent {
        area(curve.gains, name: name + ", significant gain", color: color)
        if !curve.losses.isEmpty { area(curve.losses, name: name + ", significant loss", color: color) }
    }

    private func area(_ points: [Point], name: String, color: Color) -> some ChartContent {
        AreaPlot(
            points, x: .value("Points", \.x), y: .value("Density", \.y), series: .value("Tail", name),
            stacking: .unstacked
        )
        .foregroundStyle(color.opacity(0.25))
    }

    private func line(
        _ points: [Point], name: String, color: Color, style: StrokeStyle = StrokeStyle(lineWidth: 2)
    ) -> some ChartContent {
        LinePlot(points, x: .value("Points", \.x), y: .value(name, \.y), series: .value("Estimate", name))
            .foregroundStyle(color)
            .lineStyle(style)
    }

    private func panel(_ title: String, note: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
            content()
            Text(note).font(.callout)
        }
        .panel()
        #if os(macOS)
            // On Mac, Charts exposes unlabeled roles for ranges of points.
            // Read the calculation behind each plot, with exact rows in the table below.
            .accessibilityRepresentation {
                VStack {
                    Text(title).accessibilityAddTraits(.isHeader)
                    Text(note)
                }
            }
        #endif
    }

    private func key(_ label: String, color: Color, style: StrokeStyle = StrokeStyle(lineWidth: 2)) -> some View {
        HStack {
            Path { p in
                p.move(to: .zero)
                p.addLine(to: CGPoint(x: 26, y: 0))
            }
            .stroke(color, style: style)
            .frame(width: 26, height: 1)
            Text(label).font(.caption)
        }
    }
}

extension View {
    fileprivate func chanceAxis() -> some View {
        chartYScale(domain: 0...1)
            .chartYAxis {
                AxisMarks(values: [0.0, 0.25, 0.5, 0.75, 1]) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: FloatingPointFormatStyle<Double>.Percent())
                }
            }
    }
}
