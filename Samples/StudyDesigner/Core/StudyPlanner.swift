// Adapted from StudyDesigner.Core. Copyright (c) Indelvi Limited. MIT license.

import AxiotypicStatistics
import Foundation

struct SizePoint: Sendable {
    let size: Int
    let power: Double
    let success: Double?
}

// A curve is independent of the selected size and target while the plotted range is unchanged.
final class SizeCurve: Sendable {
    let upper: Int
    let points: [SizePoint]

    init(lower: Int, upper: Int, evaluate: (Int) throws -> SizePoint) throws {
        self.upper = upper
        var samples: [SizePoint] = []
        for i in 0..<80 {
            try Task.checkCancellation()
            let size = lower + Int((Double(upper - lower) * pow(Double(i) / 79, 1.7)).rounded())
            if samples.last?.size != size { samples.append(try evaluate(size)) }
        }
        points = samples
    }
}

struct StudyPlan: Sendable {
    let request: PlanRequest
    let result: StudyResult
    let smallestGain: Double
    let success: Double?
    let powerSize: StudySize
    let successSize: StudySize?
    let sizeCurve: SizeCurve
    let comparisons: [SizePoint]
    let curves: StudyCurves

    var assumptions: Assumptions { request.assumptions }

    // A distant recommendation belongs in the table without stretching the chart.
    var sizePoints: ArraySlice<SizePoint> { comparisons.prefix { $0.size <= sizeCurve.upper } }

    var rows: [SizePoint] {
        // Sample the stable grid first, so moving the selection does not move other rows.
        let grid = sizeCurve.points
        var sizes: Set<Int> = [request.size, sizeCurve.upper]
        for index in stride(from: 0, to: grid.count, by: max(1, grid.count / 10)) {
            sizes.insert(grid[index].size)
        }
        if let power = powerSize.size { sizes.insert(power) }
        if let success = successSize?.size { sizes.insert(success) }
        return comparisons.filter { sizes.contains($0.size) }
    }
}

actor StudyPlanner {
    private var last: StudyPlan?

    func plan(_ request: PlanRequest) throws -> StudyPlan {
        try Task.checkCancellation()
        if let last, last.request == request { return last }
        let a = request.assumptions
        let test = try a.test()
        let gains = try a.gainSpread.map { try NormalDistribution(mean: a.gain, standardDeviation: $0) }
        let previous = last?.assumptions == a ? last : nil
        let sameSize = previous?.request.size == request.size ? previous : nil
        let result = try sameSize?.result ?? test.result(size: request.size, effect: a.gain)
        try Task.checkCancellation()

        let powerSize: StudySize
        let successSize: StudySize?
        if let previous, previous.request.target == request.target {
            powerSize = previous.powerSize
            successSize = previous.successSize
        } else {
            powerSize = try test.findSize(target: request.target, effect: a.gain, largestSize: PlanRequest.limit)
            try Task.checkCancellation()
            successSize = try gains.map {
                try test.findSize(target: request.target, effects: $0, largestSize: PlanRequest.limit)
            }
        }
        try Task.checkCancellation()

        // As in the .NET planner, compare each recommendation with the range so far.
        let recommendations = [powerSize.size, successSize?.size].compactMap { $0 }
        var visible = request.size
        for size in recommendations where size <= 10 * visible {
            visible = max(visible, size)
        }
        let upper = min(PlanRequest.limit, Int(axisEnd(max(10, 1.35 * Double(visible))).rounded()))
        // A probability depends on the size and assumptions, even when a new target
        // changes the range of the chart. Only retain points from the last plan.
        let known = Dictionary(uniqueKeysWithValues: (previous?.comparisons ?? []).map { ($0.size, $0) })
        func point(at size: Int) throws -> SizePoint {
            if let point = known[size] { return point }
            let power: Double
            if size == request.size {
                power = result.power
            } else if size == powerSize.size {
                power = powerSize.probability
            } else {
                power = try test.power(size: size, effect: a.gain)
            }
            let chance = try gains.map { effects in
                if let successSize, successSize.size == size { return successSize.probability }
                return try test.probabilityOfSuccess(size: size, effects: effects)
            }
            return SizePoint(size: size, power: power, success: chance)
        }
        let sizeCurve: SizeCurve
        if let cached = previous?.sizeCurve, cached.upper == upper {
            sizeCurve = cached
        } else {
            sizeCurve = try SizeCurve(lower: a.smallestSize, upper: upper, evaluate: point)
        }

        // Include the exact chances for the selection and both recommendations.
        var points = sizeCurve.points
        for size in [request.size] + recommendations where !points.contains(where: { $0.size == size }) {
            try Task.checkCancellation()
            points.append(try point(at: size))
        }
        points.sort { $0.size < $1.size }
        let success = points.first { $0.size == request.size }?.success
        let curves = try sameSize?.curves ?? StudyCurves(a, result: result, gains: gains)
        let smallestGain = try test.findEffect(size: request.size, target: request.target)
        let page = StudyPlan(
            request: request, result: result, smallestGain: smallestGain, success: success, powerSize: powerSize,
            successSize: successSize,
            sizeCurve: sizeCurve, comparisons: points, curves: curves)
        try Task.checkCancellation()
        last = page
        return page
    }
}

func axisEnd(_ value: Double) -> Double {
    let unit = pow(10, floor(log10(value)))
    let steps = [1, 1.2, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10]
    return unit * (steps.first { $0 * unit >= value * (1 - 1e-9) } ?? 10)
}
