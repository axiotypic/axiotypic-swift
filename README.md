# axiotypic-swift

Open-source Swift libraries for apps on Apple devices. They give the same results as the .NET libraries in
[axiotypic-dotnet](https://github.com/axiotypic/axiotypic-dotnet), so that an app and its server can share data and
calculations.

| Library | What it does |
| --- | --- |
| [`AxiotypicDataFrames`](Sources/AxiotypicDataFrames/AxiotypicDataFrames.docc/AxiotypicDataFrames.md) | Reads and writes the JSON of Axiotypic data frames |
| [`AxiotypicValues`](Sources/AxiotypicValues/AxiotypicValues.docc/AxiotypicValues.md) | Dates and times that keep the precision and offset of the .NET ones |

The libraries have not reached version 1.0.0, so a new release can change an API. The
[release notes](https://github.com/axiotypic/axiotypic-swift/releases) describe each breaking change.

## Use a library

In Xcode, choose **File > Add Package Dependencies** and enter `https://github.com/axiotypic/axiotypic-swift`. Or add it
to a `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/axiotypic/axiotypic-swift", .upToNextMinor(from: "0.1.0"))
],
targets: [
    .target(
        name: "MyLibrary",
        dependencies: [.product(name: "AxiotypicDataFrames", package: "axiotypic-swift")]
    )
]
```

Use `.upToNextMinor`, or **Up to Next Minor Version** in Xcode, because a release such as 0.2.0 can break your code. Until
version 0.1.0 is released, use `branch: "main"` instead.

All libraries share one version. Only the latest release is supported.

## What the libraries need

- iOS 26 or macOS 26, or later
- Xcode 26 or later

They have no dependencies.

## Contribute

See the [contributor guide](CONTRIBUTING.md) and the [security policy](SECURITY.md). The code has the
[MIT license](LICENSE).
