import SwiftUI

struct GraphDiagram: View {
    let inputs: CausalInputs
    let analysis: CausalAnalysis?

    @State private var pathIndex = 0

    private var graph: StudyGraph { inputs.graph }
    private var problemPath: ChoiceFault? {
        guard let analysis, analysis.current.faults.indices.contains(pathIndex) else {
            return analysis?.highlightedFault
        }
        return analysis.current.faults[pathIndex]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { area in
                let drawing = GraphDrawing(graph: graph, width: area.size.width)
                ScrollView(.horizontal) {
                    ZStack(alignment: .topLeading) {
                        Canvas { context, _ in
                            for link in drawing.links { draw(link, in: &context) }
                        }
                        ForEach(drawing.links.indices, id: \.self) { i in
                            let link = drawing.links[i]
                            Text(link.arrow.effectLabel)
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.55)
                                .frame(width: link.label.width, height: link.label.height)
                                .background(.background, in: Capsule())
                                .position(x: link.label.midX, y: link.label.midY)
                        }
                        ForEach(graph.variables) { variable in
                            if let frame = drawing.boxes[variable.id] { node(variable, frame) }
                        }
                    }
                    .frame(width: max(340, area.size.width), height: area.size.height)
                }
            }
            .frame(height: GraphDrawing.height(graph))
            .accessibilityHidden(true)
            if let analysis {
                if analysis.effectArrows.isEmpty {
                    Text("No directed path connects the cause to the outcome.")
                } else {
                    Label("Solid blue arrows carry the effect.", systemImage: "arrow.right").foregroundStyle(.blue)
                }
                if analysis.current.faults.count > 1 {
                    Picker("Highlight problem", selection: $pathIndex) {
                        ForEach(analysis.current.faults.indices, id: \.self) { index in
                            Text("\(index + 1). \(graph.name(analysis.current.faults[index].variable))").tag(index)
                        }
                    }
                    .pickerStyle(.menu)
                }
                if let problemPath {
                    HStack(alignment: .top) {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange).accessibilityHidden(true)
                        Text("Dashed arrows show the problem. \(analysis.explanation(problemPath))")
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("graphExplanation")
                    }
                }
            }
            Text(
                "Each number gives the change in the next variable, in standard deviations, for an increase of one standard deviation in its parent."
            )
            .foregroundStyle(.secondary)
            DisclosureGroup("Variables and arrows") {
                ForEach(graph.variables) { variable in
                    let role = role(variable)
                    Text(role.isEmpty ? variable.name : "\(variable.name) · \(role)").bold()
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(graph.arrows.filter { $0.from == variable.id }, id: \.to) { arrow in
                        Text(description(arrow)).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .font(.callout)
        .onChange(of: inputs) { pathIndex = 0 }
    }

    private func role(_ variable: GraphVariable) -> String {
        if inputs.cause == variable.id { return variable.isMeasured ? "Cause" : "Hidden cause" }
        if inputs.outcome == variable.id { return variable.isMeasured ? "Outcome" : "Hidden outcome" }
        if !variable.isMeasured { return "Hidden" }
        return inputs.adjusted.contains(variable.id) ? "Adjusted" : ""
    }

    private func node(_ variable: GraphVariable, _ frame: CGRect) -> some View {
        let label = role(variable)
        let endpoint = inputs.cause == variable.id || inputs.outcome == variable.id
        let color: Color = endpoint ? .blue : inputs.adjusted.contains(variable.id) ? .teal : .secondary
        let shape = RoundedRectangle(cornerRadius: 9)
        return VStack(spacing: 1) {
            Text(variable.name).font(.system(size: 13, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.8)
            if !label.isEmpty { Text(label).font(.system(size: 11)).foregroundStyle(.secondary) }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 4)
        .frame(width: frame.width, height: frame.height)
        .background(.background, in: shape)
        .overlay(shape.fill(color.opacity(0.08)))
        .overlay(
            shape.stroke(
                color, style: StrokeStyle(lineWidth: endpoint ? 2 : 1, dash: variable.isMeasured ? [] : [5, 3]))
        )
        .position(x: frame.midX, y: frame.midY)
    }

    private func description(_ arrow: GraphArrow) -> String {
        var text = "\(graph.name(arrow.from)) to \(graph.name(arrow.to)), effect \(StudyText.entered(arrow.effect))."
        if analysis?.effectArrows.contains(arrow) == true { text += " Carries the effect." }
        if problemPath?.arrows.contains(arrow) == true { text += " On the problem path." }
        return text
    }

    private func draw(_ link: GraphDrawing.Link, in context: inout GraphicsContext) {
        let effect = analysis?.effectArrows.contains(link.arrow) == true
        let problem = problemPath?.arrows.contains(link.arrow) == true
        let color: Color = problem ? .orange : effect ? .blue : .secondary
        var line = Path()
        line.move(to: link.start)
        line.addLine(to: link.bend)
        line.addLine(to: link.end)
        if effect { context.stroke(line, with: .color(.blue), lineWidth: problem ? 5 : 3) }
        if problem || !effect {
            context.stroke(
                line, with: .color(color),
                style: StrokeStyle(lineWidth: problem ? 3 : 1.5, dash: problem ? [7, 4] : []))
        }
        let dx = link.end.x - link.bend.x, dy = link.end.y - link.bend.y
        let length = hypot(dx, dy)
        guard length > 0 else { return }
        let scale = min(9 / length, 1.4)
        var head = Path()
        head.move(to: link.end)
        for side in [-0.5, 0.5] {
            head.addLine(
                to: CGPoint(x: link.end.x - scale * (dx + side * dy), y: link.end.y - scale * (dy - side * dx)))
        }
        head.closeSubpath()
        context.fill(head, with: .color(color))
    }
}
