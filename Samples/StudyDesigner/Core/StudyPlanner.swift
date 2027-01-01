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

    init(upper: Int, evaluate: (Int) throws -> SizePoint) throws {
        self.upper = upper
        var samples: [SizePoint] = []
        for i in 0..<80 {
            try Task.checkCancellation()
            let size = 2 + Int((Double(upper - 2) * pow(Double(i) / 79, 1.7)).rounded())
            if samples.last?.size != size { samples.append(try evaluate(size)) }
        }
        points = samples
    }
}

struct StudyPlan: Sendable {
    let request: PlanRequest
    let result: PlannedTTestResult
    let smallestGain: Double
    let success: Double?
    let powerSize: PlannedSize
    let successSize: PlannedSize?
    let sizeCurve: SizeCurve
    let sizePoints: [SizePoint]
    let curves: StudyCurves

    var assumptions: Assumptions { request.assumptions }

    var rows: [SizePoint] {
        // Sample the stable grid first, so moving the selection does not move other rows.
        let grid = sizeCurve.points
        var sizes: Set<Int> = [request.size, sizeCurve.upper]
        for index in stride(from: 0, to: grid.count, by: max(1, grid.count / 10)) {
            sizes.insert(grid[index].size)
        }
        if let power = powerSize.size { sizes.insert(power) }
        if let success = successSize?.size { sizes.insert(success) }
        return sizePoints.filter { sizes.contains($0.size) }
    }
}

actor StudyPlanner {
    private var last: StudyPlan?

    func plan(_ request: PlanRequest) throws -> StudyPlan {
        try Task.checkCancellation()
        let a = request.assumptions
        let test = try a.test()
        let gains = try a.gainSpread.map { try NormalDistribution(mean: a.gain, standardDeviation: $0) }
        let previous = last?.assumptions == a ? last : nil
        let result = try test.result(size: request.size, effect: a.gain)
        let success = try gains.map { try test.probabilityOfSuccess(size: request.size, effects: $0) }
        try Task.checkCancellation()

        let powerSize: PlannedSize
        let successSize: PlannedSize?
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
        func point(at size: Int) throws -> SizePoint {
            let power = try test.power(size: size, effect: a.gain)
            let chance = try gains.map { try test.probabilityOfSuccess(size: size, effects: $0) }
            return SizePoint(size: size, power: power, success: chance)
        }
        let sizeCurve: SizeCurve
        if let cached = previous?.sizeCurve, cached.upper == upper {
            sizeCurve = cached
        } else {
            sizeCurve = try SizeCurve(upper: upper, evaluate: point)
        }

        // Put the exact chances on both the chart and the table, even between grid points.
        var points = sizeCurve.points
        if !points.contains(where: { $0.size == request.size }) {
            points.append(SizePoint(size: request.size, power: result.power, success: success))
        }
        for size in recommendations where size <= upper && !points.contains(where: { $0.size == size }) {
            try Task.checkCancellation()
            let known = previous?.sizePoints.first { $0.size == size }
            points.append(try known ?? point(at: size))
        }
        points.sort { $0.size < $1.size }

        let curves: StudyCurves
        if let previous, previous.request.size == request.size {
            curves = previous.curves
        } else {
            curves = try StudyCurves(a, result: result, gains: gains)
        }
        let smallestGain = try test.findEffect(size: request.size, target: request.target)
        let page = StudyPlan(
            request: request, result: result, smallestGain: smallestGain, success: success, powerSize: powerSize,
            successSize: successSize,
            sizeCurve: sizeCurve, sizePoints: points, curves: curves)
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
