# ``AxiotypicStatistics``

Calculate densities, probabilities and quantiles for normal and Student's t distributions.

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

## Topics

### Distributions

- ``NormalDistribution``
- ``StudentTDistribution``
- ``DistributionError``
