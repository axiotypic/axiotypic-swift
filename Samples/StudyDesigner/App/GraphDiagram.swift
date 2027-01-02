import SwiftUI

struct GraphDiagram: View {
    @Binding var editor: GraphEditor
    let analysis: CausalAnalysis?
    let reader: ScrollViewProxy
    @Binding var item: GraphItem?
    @Binding var alert: String?
    private var inputs: CausalInputs { editor.inputs }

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
            GraphCanvas(
                editor: $editor, analysis: analysis, problemPath: problemPath, reader: reader, item: $item,
                alert: $alert
            )
            .frame(height: GraphDrawing.height(graph))
            Text(
                "Drag a box to move it. Drag from its edge to another box to draw an arrow. Select an arrow to move either end."
            )
            .foregroundStyle(.secondary)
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
                    let role = inputs.role(variable)
                    Text(role.isEmpty ? variable.name : "\(variable.name) · \(role)").bold()
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(graph.arrows.filter { $0.from == variable.id }, id: \.to) { arrow in
                        Text(description(arrow)).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .font(.callout)
        .onChange(of: inputs) { previous, current in
            if !previous.hasSameResults(as: current) { pathIndex = 0 }
        }
    }

    private func description(_ arrow: GraphArrow) -> String {
        var text = "\(graph.name(arrow.from)) to \(graph.name(arrow.to)), effect \(StudyText.entered(arrow.effect))."
        if analysis?.effectArrows.contains(arrow) == true { text += " Carries the effect." }
        if problemPath?.arrows.contains(arrow) == true { text += " On the problem path." }
        return text
    }
}
