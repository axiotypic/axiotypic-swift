// Adapted from StudyDesigner.Core. Copyright (c) Indelvi Limited. MIT license.

#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation

extension GraphDrawing {
    func handles(_ selection: GraphSelection) -> [CGPoint] {
        switch selection {
        case .variable(let id):
            guard let box = boxes[id] else { return [] }
            return [
                CGPoint(x: box.midX, y: box.minY), CGPoint(x: box.midX, y: box.maxY),
                CGPoint(x: box.minX, y: box.midY), CGPoint(x: box.maxX, y: box.midY),
            ]
        case .arrow(let from, let to):
            guard let link = links.first(where: { $0.arrow.from == from && $0.arrow.to == to }) else { return [] }
            return [link.start, link.end]
        default: return []
        }
    }

    // Only the selected arrow exposes its ends. Both can be in reach on a narrow drawing.
    func grip(at point: CGPoint, selection: GraphSelection) -> GraphDrag? {
        if case .arrow(let from, let to) = selection,
            let link = links.first(where: { $0.arrow.from == from && $0.arrow.to == to })
        {
            let tail = hypot(point.x - link.start.x, point.y - link.start.y)
            let head = hypot(point.x - link.end.x, point.y - link.end.y)
            if min(tail, head) <= 12 { return head <= tail ? .arrowEnd(from, to) : .arrowStart(from, to) }
        }
        if case .variable(let id) = selection,
            handles(selection).contains(where: { hypot(point.x - $0.x, point.y - $0.y) <= 9 })
        {
            return .newArrow(from: id)
        }
        guard let id = variable(at: point), let box = boxes[id] else { return nil }
        return box.insetBy(dx: 9, dy: 9).contains(point) ? .variable(id) : .newArrow(from: id)
    }

    func variable(at point: CGPoint) -> Int? {
        placement.variables.last { boxes[$0.id]?.contains(point) == true }?.id
    }

    func selection(at point: CGPoint) -> GraphSelection {
        if let id = variable(at: point) { return .variable(id) }
        let link =
            links.last { $0.label.contains(point) }
            ?? links.last { near(point, $0.start, $0.bend) || near(point, $0.bend, $0.end) }
        guard let link else { return .none }
        return .arrow(link.arrow.from, link.arrow.to)
    }

    private func near(_ point: CGPoint, _ start: CGPoint, _ end: CGPoint) -> Bool {
        let x = point.x - start.x, y = point.y - start.y
        let dx = end.x - start.x, dy = end.y - start.y
        let length = dx * dx + dy * dy
        let t = length > 0 ? min(1, max(0, (x * dx + y * dy) / length)) : 0
        return hypot(x - t * dx, y - t * dy) <= 7
    }

    // Work from the boxes visible at the start, including any automatic arrangement.
    // Keep the pointer's offset from the center. Do not trigger a new layout mid-drag.
    func preview(_ editor: inout GraphEditor, by distance: CGSize) throws -> Bool {
        guard case .variable(let id) = editor.drag, let variable = placement.variable(id),
            let box = boxes[id]
        else { return false }
        let x = min(1, max(0, variable.x + distance.width / travel.width))
        let y = min(1, max(0, variable.y + distance.height / travel.height))
        let moved = CGRect(x: 6 + x * travel.width, y: 6 + y * travel.height, width: box.width, height: box.height)
        guard !boxes.contains(where: { $0.key != id && moved.insetBy(dx: -10, dy: -10).intersects($0.value) }) else {
            return false
        }
        try editor.previewMove(x: x, y: y, fromRows: rearranged)
        return true
    }

    func nudge(_ editor: inout GraphEditor, id: Int, right: Int, down: Int) throws {
        try editor.beginDrag(.variable(id))
        defer { editor.cancelDrag() }
        let step = CGSize(width: 0.02 * Double(right) * travel.width, height: 0.02 * Double(down) * travel.height)
        if try preview(&editor, by: step) { try editor.finishDrag() }
    }
}

extension GraphSelection {
    var removal: GraphEdit? {
        switch self {
        case .variable(let id): .removeVariable(id)
        case .arrow(let from, let to): .removeArrow(from, to)
        default: nil
        }
    }
}
