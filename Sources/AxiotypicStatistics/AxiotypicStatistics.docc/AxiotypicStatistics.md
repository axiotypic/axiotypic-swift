# ``AxiotypicStatistics``

Calculate densities, probabilities and quantiles for the normal, Student's t and noncentral t distributions.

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

## Limits and errors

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

### Distributions

- ``NormalDistribution``
- ``StudentTDistribution``
- ``NoncentralStudentTDistribution``
- ``DistributionError``
