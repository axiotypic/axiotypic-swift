import SwiftUI

extension CausalInputs {
    func role(_ variable: GraphVariable) -> String {
        if cause == variable.id { return variable.isMeasured ? "Cause" : "Hidden cause" }
        if outcome == variable.id { return variable.isMeasured ? "Outcome" : "Hidden outcome" }
        if !variable.isMeasured { return "Hidden" }
        return adjusted.contains(variable.id) ? "Adjusted" : ""
    }
}

struct GraphCanvas: View {
    @Binding var editor: GraphEditor
    let analysis: CausalAnalysis?
    let problemPath: ChoiceFault?
    let reader: ScrollViewProxy
    @Binding var item: GraphItem?
    @Binding var alert: String?
    @Environment(\.scenePhase) private var phase
    @State private var original: GraphDrawing?
    @State private var pointer: CGPoint?
    @GestureState private var pressed = false
    @FocusState private var focus: GraphSelection?
    @Namespace private var space

    private var inputs: CausalInputs { editor.inputs }

    var body: some View {
        GeometryReader { area in
            let width = max(340, area.size.width)
            let drawing = GraphDrawing(graph: editor.drawing, width: width)
            ScrollView(.horizontal) {
                ZStack(alignment: .topLeading) {
                    Canvas { context, _ in
                        for link in drawing.links { draw(link, in: &context) }
                        drawPull(drawing, in: &context)
                    }
                    ForEach(inputs.graph.variables) { variable in
                        if let frame = drawing.boxes[variable.id] {
                            part(.variable(variable.id), frame: frame, drawing: drawing) {
                                node(variable, frame)
                            }
                            .accessibilityIdentifier("box-\(variable.id)")
                        }
                    }
                    ForEach(drawing.links.indices, id: \.self) { i in
                        let link = drawing.links[i]
                        let arrow = link.arrow
                        part(.arrow(arrow.from, arrow.to), frame: link.label, drawing: drawing) {
                            Text(arrow.effectLabel)
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.55)
                                .frame(width: link.label.width, height: link.label.height)
                                .background(.background, in: Capsule())
                        }
                        .accessibilityLabel(
                            "\(inputs.graph.name(arrow.from)) to \(inputs.graph.name(arrow.to)), effect \(GraphDraft.string(arrow.effect))"
                        )
                        .accessibilityIdentifier("effect-\(arrow.from)-\(arrow.to)")
                    }
                    Canvas { context, _ in
                        for point in drawing.handles(editor.selection) {
                            let circle = Path(ellipseIn: CGRect(x: point.x - 5, y: point.y - 5, width: 10, height: 10))
                            context.fill(circle, with: .color(.white))
                            context.stroke(circle, with: .color(.accentColor), lineWidth: 2)
                        }
                    }
                    .allowsHitTesting(false)
                    // Only boxes and arrow handles claim a drag. The gaps still scroll.
                    Color.clear
                        .contentShape(
                            DragTargets(boxes: Array(drawing.boxes.values), handles: drawing.handles(editor.selection))
                        )
                        .highPriorityGesture(drag(drawing))
                        .accessibilityHidden(true)
                }
                .frame(width: width, height: area.size.height)
                .coordinateSpace(name: space)
                .contentShape(Rectangle())
                .onTapGesture { point in
                    guard original == nil else { return }
                    let hit = drawing.selection(at: point)
                    editor.select(hit)
                    focus = hit == .none ? nil : hit
                }
            }
            #if os(iOS)
                .background {
                    if UIDevice.current.userInterfaceIdiom == .pad && editor.selection != .none && item == nil {
                        GraphKeys(selection: editor.selection) { key, shift in
                            handle(key, shift: shift, drawing) == .handled
                        }
                    }
                }
            #endif
            .onChange(of: width) { editor.cancelDrag() }
        }
        .onChange(of: editor.selection) {
            // Undo and redo can restore a different selection from the focused item.
            guard original == nil, item == nil else { return }
            focus = editor.selection == .none ? nil : editor.selection
        }
        .onChange(of: pressed) { if !pressed { cancel() } }
        .onChange(of: phase) { if phase != .active { editor.cancelDrag() } }
        .onDisappear { cancel() }
    }

    private func part<Content: View>(
        _ part: GraphSelection, frame: CGRect, drawing: GraphDrawing,
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .overlay {
                if editor.selection == part {
                    RoundedRectangle(cornerRadius: 9).stroke(Color.accentColor, lineWidth: 3)
                }
            }
            .focusable(true, interactions: .edit)
            .focused($focus, equals: part)
            .onKeyPress { key in
                guard key.modifiers.intersection([.command, .control, .option]).isEmpty,
                    key.phase == .down || [.leftArrow, .rightArrow, .upArrow, .downArrow].contains(key.key)
                else { return .ignored }
                return handle(key.key, shift: key.modifiers.contains(.shift), drawing)
            }
            .onChange(of: focus == part) {
                if focus == part && original == nil {
                    editor.select(part)
                    reader.scrollTo(part)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAddTraits(editor.selection == part ? .isSelected : [])
            .accessibilityAction {
                editor.select(part)
                item = editor.selectedItem
            }
            .id(part)
            .position(x: frame.midX, y: frame.midY)
    }

    private func handle(
        _ key: KeyEquivalent, shift: Bool, _ drawing: GraphDrawing
    ) -> KeyPress.Result {
        if key == .escape {
            // Keep the original drawing until release. Further events from this press
            // must not start a fresh drag after Escape.
            editor.cancelDrag()
            return .handled
        }
        let part = editor.selection
        guard original == nil, part != .none, item == nil else { return .ignored }
        do {
            switch key {
            case .tab:
                let parts =
                    inputs.graph.variables.map { GraphSelection.variable($0.id) }
                    + inputs.graph.arrows.map { GraphSelection.arrow($0.from, $0.to) }
                guard let index = parts.firstIndex(of: part) else { return .ignored }
                let next = index + (shift ? -1 : 1)
                guard parts.indices.contains(next) else { return .ignored }
                editor.select(parts[next])
                focus = parts[next]
                reader.scrollTo(parts[next])
            case .return, .space:
                item = editor.selectedItem
            case .delete, .deleteForward, "\u{7f}", "d":
                // Some iOS keyboards do not send Delete to non-text views. D works
                // only while a graph item has focus. Never repeat a removal.
                guard let removal = part.removal else { return .ignored }
                focus = nil
                try editor.edit(removal)
            case .leftArrow, .rightArrow, .upArrow, .downArrow:
                guard case .variable(let id) = part else { return .ignored }
                let x = key == .leftArrow ? -1 : key == .rightArrow ? 1 : 0
                let y = key == .upArrow ? -1 : key == .downArrow ? 1 : 0
                try drawing.nudge(&editor, id: id, right: x, down: y)
                Task { @MainActor in
                    await Task.yield()
                    if editor.selection == part && original == nil { reader.scrollTo(part) }
                }
            default: return .ignored
            }
        } catch { report(error) }
        return .handled
    }

    private func drag(_ drawing: GraphDrawing) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(space))
            .updating($pressed) { _, down, _ in down = true }
            .onChanged { value in
                do {
                    if original == nil {
                        guard let grip = drawing.grip(at: value.startLocation, selection: editor.selection) else {
                            return
                        }
                        original = drawing
                        try editor.beginDrag(grip)
                        focus = editor.selection
                    }
                    guard let original, editor.drag != nil else { return }
                    if pointer != nil || hypot(value.translation.width, value.translation.height) > 4 {
                        pointer = value.location
                        if case .variable = editor.drag { _ = try original.preview(&editor, by: value.translation) }
                    }
                } catch { report(error) }
            }
            .onEnded { value in
                defer { cancel() }
                guard let original, let drag = editor.drag else { return }
                guard pointer != nil else {
                    focus = editor.selection
                    return
                }
                do {
                    if case .variable = drag {
                        guard try original.preview(&editor, by: value.translation) else {
                            alert = "Leave space between the boxes."
                            return
                        }
                    }
                    try editor.finishDrag(on: original.variable(at: value.location))
                    focus = editor.selection
                } catch { report(error) }
            }
    }

    private func cancel() {
        editor.cancelDrag()
        original = nil
        pointer = nil
    }

    private func report(_ error: any Error) {
        cancel()
        alert = (error as? GraphProblem)?.message ?? "Could not change the graph."
    }

    private func drawPull(_ drawing: GraphDrawing, in context: inout GraphicsContext) {
        guard let pointer, let drag = editor.drag else { return }
        let fixed: Int
        switch drag {
        case .variable: return
        case .newArrow(let id), .arrowEnd(let id, _): fixed = id
        case .arrowStart(_, let id): fixed = id
        }
        guard let box = drawing.boxes[fixed] else { return }
        var line = Path()
        line.move(to: CGPoint(x: box.midX, y: box.midY))
        line.addLine(to: pointer)
        context.stroke(line, with: .color(.accentColor), style: StrokeStyle(lineWidth: 3, dash: [6, 3]))
        if let id = drawing.variable(at: pointer), let target = drawing.boxes[id] {
            context.stroke(
                Path(roundedRect: target.insetBy(dx: -3, dy: -3), cornerRadius: 10),
                with: .color(.accentColor), lineWidth: 3)
        }
    }

    private func node(_ variable: GraphVariable, _ frame: CGRect) -> some View {
        let label = inputs.role(variable)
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
    }

    private func draw(_ link: GraphDrawing.Link, in context: inout GraphicsContext) {
        let effect = analysis?.effectArrows.contains(link.arrow) == true
        let problem = problemPath?.arrows.contains(link.arrow) == true
        let color: Color = problem ? .orange : effect ? .blue : .secondary
        var line = Path()
        line.move(to: link.start)
        line.addLine(to: link.bend)
        line.addLine(to: link.end)
        if editor.selection == .arrow(link.arrow.from, link.arrow.to) {
            context.stroke(line, with: .color(.accentColor.opacity(0.45)), lineWidth: 8)
        }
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

private struct DragTargets: Shape {
    let boxes: [CGRect]
    let handles: [CGPoint]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for box in boxes { path.addRect(box) }
        for p in handles { path.addEllipse(in: CGRect(x: p.x - 12, y: p.y - 12, width: 24, height: 24)) }
        return path
    }
}
