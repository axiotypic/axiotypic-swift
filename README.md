# axiotypic-swift

Open-source Swift libraries for apps on Apple devices. They give the same results as the .NET libraries in
[axiotypic-dotnet](https://github.com/axiotypic/axiotypic-dotnet), so that an app and its server can share data and
calculations.

| Library | What it does |
| --- | --- |
| [`AxiotypicDataFrames`](Sources/AxiotypicDataFrames/AxiotypicDataFrames.docc/AxiotypicDataFrames.md) | Reads and writes the JSON of Axiotypic data frames |
| [`AxiotypicStatistics`](Sources/AxiotypicStatistics/AxiotypicStatistics.docc/AxiotypicStatistics.md) | Calculates densities, probabilities and quantiles for the normal, Student's t and noncentral t distributions |
| [`AxiotypicValues`](Sources/AxiotypicValues/AxiotypicValues.docc/AxiotypicValues.md) | Dates and times that keep the precision and offset of the .NET ones |

The libraries have not reached version 1.0.0, so a new release can change an API. The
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

## Calculate a probability

`AxiotypicStatistics` requires a newer release than the `0.2.0` used in the data frame example above.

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

Invalid parameters and probabilities outside zero to one throw `DistributionError`. A calculation with a NaN input
returns NaN. At probabilities zero and one, the lower quantile returns negative and positive infinity, respectively.
The upper quantile reverses those endpoints.

## What the libraries need

- iOS 26 or macOS 26, or later
- Xcode 26 or later

They have no dependencies.

## Contribute

See the [contributor guide](CONTRIBUTING.md) and the [security policy](SECURITY.md). The code has the
[MIT license](LICENSE).
