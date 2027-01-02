# axiotypic-swift

These Swift libraries let apps on Apple devices share data and calculations with a .NET server. We test both
implementations with [the same examples](test-data/axiotypic-dotnet) from
[axiotypic-dotnet](https://github.com/axiotypic/axiotypic-dotnet). Each library documents where Swift differs.

| Library | What it does |
| --- | --- |
| [`AxiotypicCausal`](Sources/AxiotypicCausal/AxiotypicCausal.docc/AxiotypicCausal.md) | Checks which variables to hold fixed when estimating a total effect |
| [`AxiotypicDataFrames`](Sources/AxiotypicDataFrames/AxiotypicDataFrames.docc/AxiotypicDataFrames.md) | Reads and writes the JSON of Axiotypic data frames |
| [`AxiotypicStatistics`](Sources/AxiotypicStatistics/AxiotypicStatistics.docc/AxiotypicStatistics.md) | Calculates probabilities and quantiles for normal and t distributions, and plans t tests |
| [`AxiotypicValues`](Sources/AxiotypicValues/AxiotypicValues.docc/AxiotypicValues.md) | Dates and times that keep the precision and offset of the .NET ones |

Version 0.2.0 includes `AxiotypicDataFrames` and `AxiotypicValues`. The causal graph and statistics examples
below use code added after that release. To try them before the next release, open this checkout in Xcode.

Before version 1.0.0, a new minor release can change an API. The
[release notes](https://github.com/axiotypic/axiotypic-swift/releases) describe each breaking change.

## Use a library

In Xcode, choose **File > Add Package Dependencies** and enter `https://github.com/axiotypic/axiotypic-swift`. Or add it
to a `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/axiotypic/axiotypic-swift", .upToNextMinor(from: "0.2.0"))
],
targets: [
    .target(
        name: "MyLibrary",
        dependencies: [.product(name: "AxiotypicDataFrames", package: "axiotypic-swift")]
    )
]
```

Use `.upToNextMinor`, or **Up to Next Minor Version** in Xcode, because a release such as 0.3.0 can break your code.

All libraries share one version. Only the latest release is supported.

## Check a causal graph

Suppose a student's prior grade affects both the choice to take tutoring and the chance of passing an exam.
To estimate the total effect of tutoring, compare students with the same prior grade. If tutoring changes
how much students practice, holding practice fixed would remove part of the effect.

`AxiotypicCausal` checks these choices against the arrows you specify. It reports paths that explain a
failed check and finds alternative sets of measured variables. See the
[tutoring example](Sources/AxiotypicCausal/AxiotypicCausal.docc/AxiotypicCausal.md).

## Calculate a probability

`AxiotypicStatistics` uses `Double`. A normal distribution needs a finite mean and a positive, finite standard deviation.
Student's t accepts 0.01 to 1e15 degrees of freedom, a finite location and a positive, finite scale.
The noncentral t distribution accepts the same range of degrees of freedom. Its noncentrality is the true difference
from the value under test in standard errors, from -1e15 to 1e15 inclusive.

```swift
import AxiotypicStatistics

let scores = try NormalDistribution(mean: 50, standardDeviation: 10)
let chance = scores.upperProbability(70)      // About 0.02275
let cutoff = try scores.upperQuantile(0.05)   // About 66.45
```

To calculate the chance that a t test detects a given difference, see the
[power example](Sources/AxiotypicStatistics/AxiotypicStatistics.docc/AxiotypicStatistics.md#calculate-the-power-of-a-t-test).

Invalid distribution parameters and probabilities outside zero to one throw `DistributionError`. A distribution
method given NaN returns NaN. At probabilities zero and one, the lower quantile returns negative and positive
infinity, respectively. The upper quantile reverses those endpoints.

## Plan a t test

`PlannedTTest` calculates power for a fixed effect and the probability of success for an uncertain effect.
For example, a study comparing two group means needs 64 people per group for 80% power if the true gain is 5 points
and the standard deviation is 10. If the gain itself has a normal distribution with mean 5 and standard deviation 3,
the study needs 148 per group for an 80% chance of detecting a real gain. Both calculations use a one-sided test
at the 2.5% level. See the
[planning example](Sources/AxiotypicStatistics/AxiotypicStatistics.docc/AxiotypicStatistics.md#choose-a-study-size).

Run [Study Designer](Samples/StudyDesigner) on a Mac, iPhone or iPad to try other designs, compare sizes and
copy the results as a report or Swift code.

## What the libraries need

- iOS 26 or macOS 26, or later
- Xcode 26 or later

They have no dependencies.

## Contribute

See the [contributor guide](CONTRIBUTING.md) and the [security policy](SECURITY.md). The code has the
[MIT license](LICENSE).
