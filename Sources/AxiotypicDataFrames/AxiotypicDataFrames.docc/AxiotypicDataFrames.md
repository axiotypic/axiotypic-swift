# ``AxiotypicDataFrames``

Read and write the JSON of Axiotypic data frames.

## Overview

A ``DataFrame`` is a table of named columns, and each column is a ``Series``. The values are in an array of their own
Swift type, so a chart can use them without a conversion. In this example, `na_int32` allows a missing
integer. The second row contains `null`, which Swift reads as `nil`.

```swift
import AxiotypicDataFrames
import Foundation

let data = Data(#"{"col":[{"name":"learned","vec":{"d":"na_int32","l":3,"v":[12,null,15]}}]}"#.utf8)
let frame = try DataFrame(json: data)
if let learned = frame["learned"], case .int32(let counts) = learned.values {
    print(counts == [12, nil, 15])  // true
}
let numbers = frame["learned"]?.values.doubles  // Any numeric column as an array of optional Double values.
```

`DataFrame` and `Series` are `Codable`, so they can also be properties of your own types. To write them that way, set the
`outputFormatting` of the encoder to `.sortedKeys`. .NET needs the type of a column before its values, and a `JSONEncoder`
otherwise writes properties in any order. `json()` does this for you.

## Use a generated API client

A client from [swift-openapi-generator](https://github.com/apple/swift-openapi-generator) can return `DataFrame` in place
of the type that it generates. If the API description calls the schema `DataFrame`, add this to
`openapi-generator-config.yaml`:

```yaml
additionalImports:
  - AxiotypicDataFrames
typeOverrides:
  schemas:
    DataFrame: AxiotypicDataFrames.DataFrame
```

The name on the left is the one under `components/schemas`. The generator can't replace a schema that has no name there.
Add `AxiotypicDataFrames` to the dependencies of the target that has the client.

The client reads a frame as `DataFrame(json:)` does. It also sorts the properties of a frame that it sends, as .NET needs.
To leave out columns of an unknown type, write `AxiotypicDataFrames.PartialDataFrame` instead.

If the client can't send a frame, the text of its `ClientError` contains the request, with the values. They can be
personal, so log the `localizedDescription` instead.

## Columns of a new type

A later version of the format can add a type. `DataFrame` refuses a frame that has a column of an unknown type, so that
a column can't disappear from an analysis without anyone noticing.

An app that people update rarely may prefer to show the other columns. Ask for that with ``PartialDataFrame``, and tell
people what is missing:

```swift
let partial = try PartialDataFrame(json: data)
for column in partial.frame.unsupportedColumns {
    print(column.name ?? "", column.type)  // such as "score int128"
}
```

A frame that lacks columns can't be written, because they would be lost. Any other problem is still an error.
`PartialDataFrame` is `Codable`, so it can also be a property of your own types.

## Errors

A `DecodingError` says where the problem is and what is wrong, with the name of a type that is unknown. It never contains
a value or a label, which can be personal. An `EncodingError` does not contain the data frame.

## Differences from .NET

The [shared test data](https://github.com/axiotypic/axiotypic-swift/tree/main/test-data/axiotypic-dotnet) checks that
Swift accepts, rejects and writes what .NET does, except for these cases. None changes a value that .NET wrote.

- .NET has no counterpart of `PartialDataFrame`.
- `Decodable` does not show repeated properties, or the order of properties. Swift accepts both, and .NET rejects them.
- A `Decimal` does not keep trailing zeros. Swift reads 12.50 and writes 12.5.
- Labels are read in alphabetical order.
- `JSONEncoder` and `JSONDecoder` take "é" and "e" with a combining accent to be one property. Swift rejects a set of
  labels that has both, and .NET accepts it. Columns and values can have both.
- Swift checks whole numbers with `Decimal`. A fraction beyond its precision can still be lost.
- `JSONDecoder` reads 1.0 and 1e0 as the whole number 1. Swift accepts a length that is written like that, and .NET
  rejects it.
- `JSONDecoder` rejects a number with an exponent that is out of range, such as 1e-400. .NET reads it as zero.
