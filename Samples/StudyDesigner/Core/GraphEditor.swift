// Adapted from StudyDesigner.Core. Copyright (c) Indelvi Limited. MIT license.

import Foundation

enum GraphSelection: Hashable, Sendable {
    case none
    case variable(Int)
    case arrow(Int, Int)
    case newArrow(from: Int?, to: Int?)

    func kept(in graph: StudyGraph) -> Self {
        func keep(_ id: Int?) -> Int? { id.flatMap { graph.variable($0)?.id } }
        switch self {
        case .variable(let id): return keep(id) == nil ? .none : self
        case .arrow(let from, let to): return graph.arrow(from: from, to: to) == nil ? .none : self
        case .newArrow(let from, let to): return .newArrow(from: keep(from), to: keep(to))
        case .none: return .none
        }
    }
}

enum GraphDrag: Equatable, Sendable {
    case variable(Int)
    case newArrow(from: Int)
    case arrowStart(Int, Int)
    case arrowEnd(Int, Int)
}

// A drag changes the preview only. Saving, analysis and history always use the committed inputs.
struct GraphEditor: Sendable {
    private struct State: Sendable {
        var inputs: CausalInputs
        var selection: GraphSelection = .none
    }

    private var state: State
    private var before: [State] = []
    private var after: [State] = []
    private var preview: CausalInputs?
    private(set) var drag: GraphDrag?

    init(_ inputs: CausalInputs) {
        state = State(inputs: inputs)
    }

    var inputs: CausalInputs { state.inputs }
    var selection: GraphSelection { state.selection }
    var drawing: StudyGraph { (preview ?? inputs).graph }
    var canUndo: Bool { !before.isEmpty }
    var canRedo: Bool { !after.isEmpty }

    mutating func open(_ data: Data) throws -> String? {
        let file = try GraphFile.read(data)
        self = Self(file.inputs)
        return file.note
    }

    mutating func select(_ part: GraphSelection) {
        cancelDrag()
        state.selection = part.kept(in: inputs.graph)
    }

    mutating func edit(_ edit: GraphEdit) throws {
        let changed = try inputs.applying(edit)
        cancelDrag()
        guard changed != inputs else { return }
        var selection = state.selection.kept(in: changed.graph)
        switch edit {
        case .addVariable, .addNamedVariable:
            if let new = changed.graph.variables.last { selection = .variable(new.id) }
        case .addArrow(let from, let to, _), .reconnect(_, _, let from, let to, _):
            selection = .arrow(from, to)
        case .reverse(let from, let to):
            selection = .arrow(to, from)
        default: break
        }
        commit(changed, selection: selection)
    }

    // A change of study design and its adjustments form one undoable edit.
    mutating func apply(_ changed: CausalInputs, to original: CausalInputs) {
        guard original == inputs, changed != inputs else { return }
        cancelDrag()
        commit(changed, selection: .none)
    }

    private mutating func commit(_ inputs: CausalInputs, selection: GraphSelection) {
        before.append(state)
        after.removeAll()
        state = State(inputs: inputs, selection: selection)
    }

    mutating func undo() {
        cancelDrag()
        guard let previous = before.popLast() else { return }
        after.append(state)
        state = previous
    }

    mutating func redo() {
        cancelDrag()
        guard let next = after.popLast() else { return }
        before.append(state)
        state = next
    }

    mutating func beginDrag(_ part: GraphDrag) throws {
        let selection: GraphSelection
        switch part {
        case .variable(let id), .newArrow(let id):
            guard inputs.graph.variable(id) != nil else { throw GraphProblem.unknownVariable }
            selection = .variable(id)
        case .arrowStart(let from, let to), .arrowEnd(let from, let to):
            guard inputs.graph.arrow(from: from, to: to) != nil else { throw GraphProblem.unknownArrow }
            selection = .arrow(from, to)
        }
        select(selection)
        drag = part
    }

    mutating func previewMove(x: Double, y: Double, fromRows: Bool = false) throws {
        guard case .variable(let id) = drag else { return }
        let start = fromRows ? inputs.graph.arranged(keepingHeight: true) : inputs.graph
        let moved = try start.moving(id, x: x, y: y)
        // Returning to the start also discards the temporary spacing of crowded boxes.
        preview = moved == start ? nil : try inputs.replacing(graph: moved, adjusted: inputs.adjusted)
    }

    mutating func cancelDrag() {
        drag = nil
        preview = nil
    }

    // An interrupted gesture may still deliver a final pointer event. Ignore it.
    mutating func finishDrag(on target: Int? = nil) throws {
        guard let drag else { return }
        defer { cancelDrag() }
        switch drag {
        case .variable:
            if let preview, preview != inputs { commit(preview, selection: state.selection) }
        case .newArrow(let from):
            if let target { try edit(.addArrow(from, target)) }
        case .arrowStart(let from, let to):
            if let target { try edit(.reconnect(from, to, from: target, to: to)) }
        case .arrowEnd(let from, let to):
            if let target { try edit(.reconnect(from, to, from: from, to: target)) }
        }
    }
}
