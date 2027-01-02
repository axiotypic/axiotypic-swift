// Adapted from StudyDesigner.Core. Copyright (c) Indelvi Limited. MIT license.

import AxiotypicStatistics

// Each variable is a weighted sum of its parents plus independent noise.
// Rows follow the arrows, so the parents' covariances are known before the child's.
struct LinearModel {
    struct Impossible: Error {
        let variable: Int
        let explained: Double
    }

    private struct Term {
        let parent: Int
        let effect: Double
    }

    private let graph: StudyGraph
    private let order: [Int]
    private let parents: [[Term]]
    private let covariance: [[Double]]
    private let noise: [Double]

    init(graph: StudyGraph, order: [Int]) throws {
        let parents = try order.map { id in
            try graph.arrows.filter { $0.to == id }.map { arrow in
                guard let index = order.firstIndex(of: arrow.from) else { throw GraphProblem.unknownVariable }
                return Term(parent: index, effect: arrow.effect)
            }
        }
        var noise: [Double] = []
        covariance = try Self.covariances(parents) { row, explained in
            guard explained <= 0.999 else { throw Impossible(variable: order[row], explained: explained) }
            noise.append(1 - explained)
            return 1
        }
        self.graph = graph
        self.order = order
        self.parents = parents
        self.noise = noise
    }

    private static func covariances(
        _ parents: [[Term]], variance: (Int, Double) throws -> Double
    ) rethrows -> [[Double]] {
        var matrix = Array(repeating: Array(repeating: 0.0, count: parents.count), count: parents.count)
        for (row, terms) in parents.enumerated() {
            for column in 0..<row {
                let value = terms.reduce(0.0) { $0 + $1.effect * matrix[$1.parent][column] }
                matrix[row][column] = value
                matrix[column][row] = value
            }
            let explained = terms.reduce(0.0) { $0 + $1.effect * matrix[row][$1.parent] }
            matrix[row][row] = try variance(row, explained)
        }
        return matrix
    }

    private func index(_ id: Int) throws -> Int {
        guard let position = order.firstIndex(of: id) else { throw GraphProblem.unknownVariable }
        return position
    }

    // Propagating a unit change adds the products along all directed paths, including indirect ones.
    func effect(of cause: Int, on outcome: Int) throws -> Double {
        var change = Array(repeating: 0.0, count: order.count)
        for (row, id) in order.enumerated() {
            change[row] = id == cause ? 1 : parents[row].reduce(0.0) { $0 + $1.effect * change[$1.parent] }
        }
        return try change[index(outcome)]
    }

    func regress(cause: Int, outcome: Int, adjusted: [Int]) throws -> (coefficient: Double, spread: Double) {
        let rows = try (adjusted + [cause, outcome]).map(index)
        let matrix = rows.map { row in rows.map { covariance[row][$0] } }
        let factor = try Self.cholesky(matrix)
        // The last two rows give the variation left after adjusting for the earlier variables.
        let k = adjusted.count
        let left = factor[k][k]
        return (factor[k + 1][k] / left, factor[k + 1][k + 1] / left)
    }

    // Lower triangle L of a positive definite covariance matrix L * Lᵀ.
    static func cholesky(_ matrix: [[Double]]) throws -> [[Double]] {
        var lower = Array(repeating: Array(repeating: 0.0, count: matrix.count), count: matrix.count)
        for row in matrix.indices {
            for column in 0...row {
                var value = matrix[row][column]
                // Round once per subtraction, as in .NET. An extra rounding can move
                // an adjusted coefficient across the cutoff for the size search.
                for k in 0..<column {
                    value = value.addingProduct(-lower[row][k], lower[column][k])
                }
                if row == column {
                    guard value > 0 else { throw PlanningError.noConvergence }
                    lower[row][column] = value.squareRoot()
                } else {
                    lower[row][column] = value / lower[column][column]
                }
            }
        }
        return lower
    }

    // Random assignment keeps the cause's variance at one and the noise of every other variable
    // unchanged. Convert each remaining coefficient to the new standard deviations.
    func randomized(cause: Int) throws -> StudyGraph? {
        let assigned = try index(cause)
        var changed = parents
        changed[assigned] = []
        let matrix = Self.covariances(changed) { row, explained in
            row == assigned ? 1 : explained + noise[row]
        }
        let spreads = order.indices.map { matrix[$0][$0].squareRoot() }
        var arrows: [GraphArrow] = []
        for var arrow in graph.arrows where arrow.to != cause {
            let effect = try arrow.effect * spreads[index(arrow.from)] / spreads[index(arrow.to)]
            // Round only for display. Two paths can otherwise leave a false effect.
            arrow.effect = effect
            guard abs(arrow.effect) <= StudyGraph.largestEffect else { return nil }
            arrows.append(arrow)
        }
        return try StudyGraph(variables: graph.variables, arrows: arrows, lines: graph.lines)
    }
}
