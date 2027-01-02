#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation

// Layout is independent of the selection. Changing an adjustment only changes the highlights.
struct GraphDrawing {
    struct Link {
        let arrow: GraphArrow
        let start, bend, end: CGPoint
        let label: CGRect
    }

    let placement: StudyGraph
    let travel: CGSize
    let boxes: [Int: CGRect]
    let links: [Link]
    let rearranged: Bool

    static func height(_ graph: StudyGraph) -> Double { 72 + 84 * Double(graph.lines - 1) }

    init(graph: StudyGraph, width: Double) {
        let bounds = CGRect(x: 0, y: 0, width: max(width, 340), height: Self.height(graph))
        let boxWidth = min(138, (bounds.width - 40) / 3)
        let range = CGSize(width: bounds.width - boxWidth - 12, height: bounds.height - 60)
        travel = range
        func positions(_ item: StudyGraph) -> [Int: CGRect] {
            var result: [Int: CGRect] = [:]
            for node in item.variables {
                result[node.id] = CGRect(
                    x: 6 + node.x * range.width, y: 6 + node.y * range.height,
                    width: boxWidth, height: 48)
            }
            return result
        }

        let saved = positions(graph)
        let crowded = saved.contains { id, box in
            saved.contains { $0.key != id && box.insetBy(dx: -10, dy: -10).intersects($0.value) }
        }
        rearranged = crowded
        placement = crowded ? graph.arranged(keepingHeight: true) : graph
        let frames = crowded ? positions(placement) : saved
        boxes = frames
        var occupied = frames.values.map { $0.insetBy(dx: -2, dy: -2) }
        var routes: [(arrow: GraphArrow, start: CGPoint, bend: CGPoint, end: CGPoint)] = []
        for arrow in graph.arrows {
            guard let from = frames[arrow.from], let to = frames[arrow.to] else { continue }
            let others = frames.filter { $0.key != arrow.from && $0.key != arrow.to }.values
            let bend = Self.route(from, to, avoiding: Array(others), in: bounds)
            let start = Self.edge(from, toward: bend)
            let end = Self.edge(to, toward: bend)
            routes.append((arrow, start, bend, end))
            // Reserve every arrowhead before placing the first label, regardless of file order.
            occupied.append(CGRect(x: end.x - 11, y: end.y - 11, width: 22, height: 22))
        }
        links = routes.map { route in
            let label = Self.placeLabel(route.start, route.bend, route.end, avoiding: occupied, in: bounds)
            occupied.append(label.insetBy(dx: -2, dy: -2))
            return Link(arrow: route.arrow, start: route.start, bend: route.bend, end: route.end, label: label)
        }
    }

    private static func edge(_ box: CGRect, toward point: CGPoint) -> CGPoint {
        let dx = point.x - box.midX, dy = point.y - box.midY
        let factor = 0.5 / max(abs(dx) / box.width, abs(dy) / box.height)
        return CGPoint(x: box.midX + dx * factor, y: box.midY + dy * factor)
    }

    // Try a straight line first. A path that skips a row may need to go around a box.
    private static func route(_ from: CGRect, _ to: CGRect, avoiding boxes: [CGRect], in bounds: CGRect) -> CGPoint {
        let middle = CGPoint(x: (from.midX + to.midX) / 2, y: (from.midY + to.midY) / 2)
        let dx = to.midX - from.midX, dy = to.midY - from.midY
        let length = hypot(dx, dy)
        func crosses(_ box: CGRect, from start: CGRect, to end: CGPoint) -> Bool {
            // Intersect the segment's parameter interval with each side of the rectangle.
            var low = 0.0, high = 1.0
            for (a, b, minValue, maxValue) in [
                (start.midX, end.x, box.minX, box.maxX), (start.midY, end.y, box.minY, box.maxY),
            ] {
                if a == b {
                    if a < minValue || a > maxValue { return false }
                } else {
                    let u = (minValue - a) / (b - a), v = (maxValue - a) / (b - a)
                    low = max(low, min(u, v))
                    high = min(high, max(u, v))
                }
            }
            return low <= high
        }
        for offset in [0.0, 48, -48, 80, -80, 112, -112, 144, -144] {
            let point = CGPoint(x: middle.x - offset * dy / length, y: middle.y + offset * dx / length)
            guard bounds.insetBy(dx: 4, dy: 4).contains(point), !from.contains(point), !to.contains(point) else {
                continue
            }
            if !boxes.contains(where: { crosses($0, from: from, to: point) || crosses($0, from: to, to: point) }) {
                return point
            }
        }
        return middle
    }

    private static func placeLabel(
        _ start: CGPoint, _ bend: CGPoint, _ end: CGPoint, avoiding occupied: [CGRect], in bounds: CGRect
    ) -> CGRect {
        let dx = end.x - start.x, dy = end.y - start.y
        let length = max(1, hypot(dx, dy))
        var best = CGRect.zero
        var cost = Double.infinity
        // A third box can occupy the only space beside a short arrow.
        // Try the nearest positions first, then clear the width of that box.
        for shift in [0.0, -16, 16, -32, 32, -56, 56, -80, 80, -104, 104] {
            for distance in [0.0, 16, -16, 30, -30, 46, -46] {
                let x = bend.x + (shift * dx - distance * dy) / length
                let y = bend.y + (shift * dy + distance * dx) / length
                let label = CGRect(
                    x: min(max(0, x - 21), bounds.width - 42),
                    y: min(max(0, y - 9), bounds.height - 18), width: 42, height: 18)
                // Keep the head and enough shaft visible on short arrows.
                guard !label.insetBy(dx: -14, dy: -10).contains(end),
                    !label.insetBy(dx: -6, dy: -5).contains(start)
                else { continue }
                let overlap = occupied.reduce(0.0) { area, rect in
                    let part = rect.intersection(label)
                    return area + (part.isNull ? 0 : part.width * part.height)
                }
                if overlap == 0 { return label }
                if overlap < cost { best = label; cost = overlap }
            }
        }
        return best
    }
}
