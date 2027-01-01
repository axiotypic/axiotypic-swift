// Adapted from Axiotypic.Statistics. Copyright (c) Indelvi Limited. MIT license.

/// The outcome of a search for the smallest study that meets a target probability.
public struct PlannedSize: Sendable {
    /// Whether the search found a size and, if it did not, why it stopped.
    public enum Status: Sendable {
        /// The study meets the target at this size and no smaller allowed size does.
        case found
        /// The target is below the ceiling but the largest size falls short.
        case largestSizeTooSmall
        /// The target is at or above the probability ceiling.
        case outOfReach
    }

    /// The requested power or probability of success.
    public let target: Double
    /// The largest number of observations, pairs or people per group allowed in the search.
    public let largestSize: Int
    /// An upper bound on the probability, independent of the search limit.
    public let ceiling: Double
    /// The smallest size that meets the target, or nil when the search found none.
    public let size: Int?
    /// The probability at the chosen size, or at the search limit if the search found none.
    public let probability: Double

    /// The reason the search stopped.
    public var status: Status {
        if size != nil { return .found }
        return target < ceiling ? .largestSizeTooSmall : .outOfReach
    }

    init(target: Double, largestSize: Int, ceiling: Double, evaluate: (Int) throws -> Double) throws {
        guard largestSize >= 2 else { throw PlanningError.invalidSize }
        self.target = target
        self.largestSize = largestSize
        self.ceiling = ceiling
        guard target < ceiling else {
            size = nil
            probability = try evaluate(largestSize)
            return
        }

        // Double until the target lies between low and high. Keep low below
        // target and high at or above it while halving the remaining interval.
        var low = 1
        var high = 2
        var chance = try evaluate(high)
        while chance < target && high < largestSize {
            low = high
            high += min(high, largestSize - high)
            chance = try evaluate(high)
        }
        if chance >= target {
            while high - low > 1 {
                let middle = low + (high - low) / 2
                let value = try evaluate(middle)
                if value >= target {
                    high = middle
                    chance = value
                } else {
                    low = middle
                }
            }
            size = high
        } else {
            size = nil
        }
        probability = chance
    }
}
