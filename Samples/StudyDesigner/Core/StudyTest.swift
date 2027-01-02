import AxiotypicStatistics

// The planner uses the package's tests of means and the sample's regression calculation.
enum StudyTest: Sendable {
    case means(PlannedTTest)
    case regression(RegressionTest)

    func power(size: Int, effect: Double) throws -> Double {
        switch self {
        case .means(let test): try test.power(size: size, effect: effect)
        case .regression(let test): try test.power(size: size, effect: effect)
        }
    }

    func result(size: Int, effect: Double) throws -> StudyResult {
        switch self {
        case .means(let test):
            let r = try test.result(size: size, effect: effect)
            return StudyResult(
                size: size, standardError: r.standardError, degreesOfFreedom: r.degreesOfFreedom,
                criticalEstimate: r.criticalEstimate, power: r.power, wrongSignRate: r.wrongSignRate,
                exaggeration: r.exaggeration)
        case .regression(let test): return try test.result(size: size, effect: effect)
        }
    }

    func findEffect(size: Int, target: Double) throws -> Double {
        switch self {
        case .means(let test): try test.findEffect(size: size, target: target)
        case .regression(let test): try test.findEffect(size: size, target: target)
        }
    }

    func probabilityOfSuccess(size: Int, effects: NormalDistribution) throws -> Double {
        switch self {
        case .means(let test): try test.probabilityOfSuccess(size: size, effects: effects)
        case .regression(let test): try test.probabilityOfSuccess(size: size, effects: effects)
        }
    }

    func findSize(target: Double, effect: Double, largestSize: Int) throws -> StudySize {
        switch self {
        case .means(let test): try StudySize(test.findSize(target: target, effect: effect, largestSize: largestSize))
        case .regression(let test): try test.findSize(target: target, effect: effect, largestSize: largestSize)
        }
    }

    func findSize(target: Double, effects: NormalDistribution, largestSize: Int) throws -> StudySize {
        switch self {
        case .means(let test): try StudySize(test.findSize(target: target, effects: effects, largestSize: largestSize))
        case .regression(let test): try test.findSize(target: target, effects: effects, largestSize: largestSize)
        }
    }
}

extension StudySize {
    init(_ plan: PlannedSize) {
        self.init(
            size: plan.size, largestSize: plan.largestSize, probability: plan.probability,
            ceiling: plan.ceiling, status: plan.status)
    }
}
