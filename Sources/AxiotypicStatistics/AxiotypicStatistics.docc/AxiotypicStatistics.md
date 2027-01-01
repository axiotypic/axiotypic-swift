# ``AxiotypicStatistics``

Plan t tests and calculate densities, probabilities and quantiles for normal and t distributions.

## Overview

A probability is an area under the density curve. A quantile answers the reverse question. Given an area, where
does it end? For scores with a normal distribution, the following example finds the chance of scoring above 70
and the score that just 5% exceed.

```swift
import AxiotypicStatistics

let scores = try NormalDistribution(mean: 50, standardDeviation: 10)
let chance = scores.upperProbability(70)     // About 0.02275
let cutoff = try scores.upperQuantile(0.05)  // About 66.45
```

Use `cumulativeProbability` and `quantile` for the area to the left of a value. Use `upperProbability` and
`upperQuantile` for the area to its right. For example, the standard normal probability above 10 is about
7.62 × 10⁻²⁴. The probability below 10 rounds to one, so subtracting it from one would give zero.

`density` gives the height of the curve at a value. The height can exceed one. Use `logDensity` for its natural
logarithm, which can remain finite even when the height rounds to zero.

## Choose the inputs

- ``NormalDistribution`` needs a finite mean and a positive, finite standard deviation. Use
  ``NormalDistribution/standard`` for mean zero and standard deviation one.
- ``StudentTDistribution`` accepts degrees of freedom from 0.01 to 1e15 inclusive, as in .NET. Its location defaults
  to zero and its scale to one. The location must be finite and the scale must be positive and finite.
  To change units, multiply a standard t value by the scale and add the location.

For example, a two-sided 95% interval for the mean of 11 independent, normally distributed observations uses
10 degrees of freedom. Each tail has 2.5% of the area.

```swift
let student = try StudentTDistribution(degreesOfFreedom: 10)
let multiplier = try student.upperQuantile(0.025)  // About 2.228
```

## Calculate the power of a t test

Power is the probability that a test finds a statistically significant result for a given true difference.
Use Student's t to find the cutoff when the true difference is zero. Use ``NoncentralStudentTDistribution``
to find the chance of crossing that cutoff when the true difference is nonzero.

Suppose two independent groups each have 64 people. Scores in both groups follow normal distributions
with standard deviation 10. The true means differ by 5 points. The standard error of the difference is
10 × √(2/64), or about 1.77 points. The noncentrality is the true difference divided by that standard error.
The test uses a common estimate of the variance, so it has 64 + 64 − 2 = 126 degrees of freedom.

```swift
import AxiotypicStatistics
import Foundation

let critical = try StudentTDistribution(degreesOfFreedom: 126).upperQuantile(0.025)
let shift = 5 / (10 * sqrt(2.0 / 64))
let statistic = try NoncentralStudentTDistribution(degreesOfFreedom: 126, noncentrality: shift)
let upward = statistic.upperProbability(critical)         // About 0.8014586
let downward = statistic.cumulativeProbability(-critical) // About 0.0000009
let power = upward + downward                             // About 0.8014596
```

Both tails count for this two-sided test at the 5% level. The lower tail counts significant results in
the wrong direction. To study estimates on that side, reverse the sign of both the shift and the cutoff
and use the upper tail.

The degrees of freedom range from 0.01 to 1e15 and the noncentrality from -1e15 to 1e15, inclusive.
At zero noncentrality the results agree with standard Student's t. The noncentrality shifts the numerator
before the statistic divides by an estimated standard error. Adding a fixed amount to a central t value
would give a different distribution.

## Choose a study size

Use ``PlannedTTest`` to plan one group against a fixed value, paired differences, or two independent
groups of equal size and variance. Size counts observations for one group, pairs for paired differences
and people **per group** for two groups. For pairs, use the standard deviation of the differences.

Suppose the study above will claim a gain only. Use a one-sided test at 2.5%. At a fixed true gain
of 5 points, the chance of finding a significant gain is about 80%. Now suppose plausible true gains
follow a normal distribution with mean 5 and standard deviation 3. The probability of success averages
the chance of detecting each positive gain over that distribution. A zero or negative gain contributes
nothing. The resulting probability is about 67%.

```swift
import AxiotypicStatistics

let test = try PlannedTTest(.twoSample, standardDeviation: 10, alternative: .greater, level: 0.025)
let planned = try test.result(size: 64, effect: 5)
let detectable = try test.findEffect(size: 64, target: 0.8)  // About 4.99 points
let forPower = try test.findSize(target: 0.8, effect: 5)     // 64 per group

let gains = try NormalDistribution(mean: 5, standardDeviation: 3)
let success = try test.probabilityOfSuccess(size: 64, effects: gains)
let forSuccess = try test.findSize(target: 0.8, effects: gains)  // 148 per group
```

For a two-sided test, both tails count for power. Success requires a real gain and a significant
positive estimate at half the level. For a one-sided test for a decrease, use `.less` and negative
effects. Success then requires both a real decrease and a significant negative estimate.

The result includes the standard error, degrees of freedom and critical estimate. Among significant
estimates, `wrongSignRate` gives the fraction with the wrong sign and `exaggeration` gives their mean
absolute size as a multiple of the true effect's magnitude. Both are NaN at zero effect.

Both searches start at size 2 and include the limit, which defaults to 1,000,000. A power target must
exceed the test level. A success target must exceed zero. Both must be below one. Check the
``PlannedSize`` status before using its optional size.

- `found` gives the first size that meets the target.
- `largestSizeTooSmall` means the target is below the ceiling but the limit falls short.
- `outOfReach` means no size can achieve the target. For example, only about 95.2% of the plausible
  gains above are positive. A study can reach 98% power with 130 people per group, but it cannot reach
  a 98% probability of success.

When there is no size, `probability` gives the value at the search limit. Invalid plans throw
``PlanningError``. The standard deviation must be positive and finite, the effect finite and the
significance level at least 1e-12 and below 0.5.

For extreme inputs the planner uses the nearest supported t distribution. It limits the degrees
of freedom to 1e15 and the noncentrality to the range from -1e15 to 1e15. The result reports the
study's degrees of freedom before this limit applies.

## Distribution limits and errors

All inputs and results use `Double`. An invalid distribution parameter throws ``DistributionError``. A probability
below zero or above one also throws. After construction, passing NaN to any calculation returns NaN.

| Input | Lower tail | Upper tail |
| --- | --- | --- |
| Value of negative infinity | 0 | 1 |
| Value of positive infinity | 1 | 0 |
| Probability of 0 | Quantile of negative infinity | Quantile of positive infinity |
| Probability of 1 | Quantile of positive infinity | Quantile of negative infinity |

At either infinity the density is zero and its logarithm is negative infinity. A quantile can also be infinite
when a positive tail probability corresponds to a value outside the range of `Double`.

For the noncentral t statistic, the mean and variance are NaN at one degree of freedom or fewer.
Above one and up to two degrees of freedom, the mean is finite and the variance is infinite.
The noncentral t quantiles can round to zero for distances below the smallest normal `Double`.

## Topics

### Study planning

- ``PlannedTTest``
- ``PlannedTTestResult``
- ``PlannedSize``
- ``PlanningError``

### Distributions

- ``NormalDistribution``
- ``StudentTDistribution``
- ``NoncentralStudentTDistribution``
- ``DistributionError``
