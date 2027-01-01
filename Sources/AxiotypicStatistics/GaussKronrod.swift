// Adapted from Axiotypic.Numerics. Copyright (c) Indelvi Limited. MIT license.

import Foundation

// Adaptive quadrature on a finite interval. The seven Gauss samples also
// belong to the fifteen-point Kronrod rule, so the error estimate costs no
// further calls to the function.
enum GaussKronrod {
    struct Estimate {
        let value: Double
        let error: Double
    }

    static func integrate(
        from start: Double, to end: Double, breakpoints: [Double] = [],
        absoluteTolerance: Double = 0, relativeTolerance: Double = 1e-11,
        _ function: (Double) throws -> Double
    ) throws -> Estimate {
        let lower = min(start, end)
        let upper = max(start, end)
        let points = breakpoints.filter { $0 > lower && $0 < upper }.sorted()
        var panels: [Panel] = []
        var left = lower
        for right in points + [upper] where right > left {
            let panel = try Panel(left, right, function)
            // An initial sample may just touch a narrow peak. When the two
            // rules disagree, look on both sides before trusting a small area.
            if panel.unresolved {
                panels += try panel.split(function)
            } else {
                panels.append(panel)
            }
            left = right
        }

        // Add the current estimates afresh. Subtracting the old errors from
        // a running total can lose the last few small errors.
        while panels.count <= 1024 {
            var value = 0.0
            var error = 0.0
            var worst = 0
            for (index, panel) in panels.enumerated() {
                value += panel.value
                error += panel.error
                if panel.error > panels[worst].error { worst = index }
            }
            if error <= max(absoluteTolerance, relativeTolerance * abs(value)) {
                return Estimate(value: start < end ? value : -value, error: error)
            }
            let panel = panels.remove(at: worst)
            panels += try panel.split(function)
        }
        throw PlanningError.noConvergence
    }

    private struct Panel {
        let lower: Double
        let upper: Double
        let value: Double
        let error: Double
        let unresolved: Bool

        func split(_ function: (Double) throws -> Double) throws -> [Panel] {
            let middle = (lower + upper) / 2
            guard middle > lower, middle < upper else { throw PlanningError.noConvergence }
            return try [Panel(lower, middle, function), Panel(middle, upper, function)]
        }

        init(_ lower: Double, _ upper: Double, _ function: (Double) throws -> Double) throws {
            self.lower = lower
            self.upper = upper
            let middle = (lower + upper) / 2
            let half = (upper - lower) / 2
            let center = try function(middle)
            var fine = center * kronrod[0]
            var coarse = center * gauss[0]
            var absolute = abs(fine)
            var samples = [center]
            for i in 1..<nodes.count {
                let offset = half * nodes[i]
                let left = try function(middle - offset)
                let right = try function(middle + offset)
                samples.append(left)
                samples.append(right)
                fine += (left + right) * kronrod[i]
                absolute += (abs(left) + abs(right)) * kronrod[i]
                if i.isMultiple(of: 2) { coarse += (left + right) * gauss[i / 2] }
            }
            guard fine.isFinite, coarse.isFinite else { throw PlanningError.noConvergence }
            value = half * fine

            // QUADPACK estimates error from the rule difference, the absolute
            // deviation from the mean and a lower bound for rounding error.
            var deviation = 0.0
            for (i, sample) in samples.enumerated() {
                deviation += kronrod[(i + 1) / 2] * abs(sample - 0.5 * fine)
            }
            let difference = abs(fine - coarse)
            let ratio = deviation > 0 ? min(1, 200 * difference / deviation) : 0
            let floor = 50 * Double.ulpOfOne * absolute
            error = half * max(floor, deviation * ratio * sqrt(ratio))
            unresolved = ratio == 1 && deviation > floor
        }
    }

    // Positive abscissas and the center on [-1, 1]. The Gauss rule takes every second entry.
    private static let nodes = [
        0.0, 0.2077849550078984676, 0.4058451513773971669, 0.5860872354676911303,
        0.7415311855993944399, 0.8648644233597690728, 0.9491079123427585245, 0.9914553711208126392,
    ]
    private static let kronrod = [
        0.209482141084727828, 0.2044329400752988924, 0.1903505780647854099, 0.1690047266392679028,
        0.1406532597155259187, 0.1047900103222501838, 0.06309209262997855329, 0.02293532201052922496,
    ]
    private static let gauss = [
        0.4179591836734693878, 0.381830050505118945, 0.2797053914892766679, 0.1294849661688696933,
    ]
}
