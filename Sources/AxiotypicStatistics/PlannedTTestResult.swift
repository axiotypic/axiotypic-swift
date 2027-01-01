// Adapted from Axiotypic.Statistics. Copyright (c) Indelvi Limited. MIT license.

/// The expected performance of a t test at one true effect and study size.
public struct PlannedTTestResult: Sendable {
    /// The proposed test, including the measurement spread and the significance level.
    public let test: PlannedTTest
    /// The number of observations, pairs or people per group.
    public let size: Int
    /// The true difference from the value under test, in measurement units.
    public let effect: Double
    /// The standard deviation of the estimate, in measurement units.
    public let standardError: Double
    /// The study's degrees of freedom before the t distribution's limit of 1e15 applies.
    public let degreesOfFreedom: Double
    /// The critical t value times the planned standard error.
    ///
    /// A two-sided test uses this value and its negative.
    public let criticalEstimate: Double
    /// The probability that the test rejects the null hypothesis.
    public let power: Double
    /// The fraction of significant estimates with the wrong sign, or NaN if the true effect is zero.
    public let wrongSignRate: Double
    /// The mean absolute significant estimate divided by the absolute true effect, or NaN if the effect is zero.
    public let exaggeration: Double
}
