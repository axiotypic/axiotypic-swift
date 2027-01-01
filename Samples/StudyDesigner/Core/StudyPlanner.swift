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
    let assumptions: Assumptions
    let upper: Int
    let points: [SizePoint]

    init(_ assumptions: Assumptions, upper: Int, evaluate: (Int) throws -> SizePoint) throws {
        self.assumptions = assumptions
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
    let curves: StudyCurves

    var assumptions: Assumptions { request.assumptions }
    var selected: SizePoint { SizePoint(size: request.size, power: result.power, success: success) }

    // Include the exact selection even when the cached grid steps over it.
    var sizePoints: [SizePoint] {
        (sizeCurve.points.filter { $0.size != request.size } + [selected]).sorted { $0.size < $1.size }
    }

    var rows: [SizePoint] {
        let points = sizePoints
        return points.enumerated().compactMap { index, point in
            index.isMultiple(of: max(1, points.count / 10)) || index == points.count - 1 || point.size == request.size
                ? point : nil
        }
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

        // A remote target would compress the useful part of the graph. Still report its exact size.
        let visible =
            [request.size, powerSize.size, successSize?.size].compactMap { $0 }
            .filter { $0 <= 10 * request.size }.max() ?? request.size
        let upper = min(PlanRequest.limit, Int(axisEnd(max(10, 1.35 * Double(visible))).rounded()))
        let sizeCurve: SizeCurve
        if let cached = previous?.sizeCurve, cached.upper == upper {
            sizeCurve = cached
        } else {
            sizeCurve = try SizeCurve(a, upper: upper) { size in
                let power = try test.power(size: size, effect: a.gain)
                let chance = try gains.map { try test.probabilityOfSuccess(size: size, effects: $0) }
                return SizePoint(size: size, power: power, success: chance)
            }
        }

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
            sizeCurve: sizeCurve, curves: curves)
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
