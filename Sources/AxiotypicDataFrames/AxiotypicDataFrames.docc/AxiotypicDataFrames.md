# ``AxiotypicDataFrames``

Read and write the JSON of Axiotypic data frames.

## Overview

A ``DataFrame`` is a table of named columns, and each column is a ``Series``. The values are in an array of their own
Swift type, so a chart can use them without a conversion.

```swift
import AxiotypicDataFrames

let frame = try DataFrame(json: data)
if let learned = frame["learned"], case .int32(let counts) = learned.values {
    print(counts)  // [12, nil, 15]
}
print(frame["learned"]?.values.doubles)  // any numeric type, as Double
```

`DataFrame` and `Series` are `Codable`, so they can also be properties of your own types. To write them that way, set the
`outputFormatting` of the encoder to `.sortedKeys`. .NET needs the type of a column before its values, and a `JSONEncoder`
otherwise writes properties in any order. `json()` does this for you.

## Columns of a new type

A later version of the format can add a type. A frame that has a column of an unknown type can still be read. The column
goes to `unsupportedColumns`, with its name and type, and the other columns work as usual. Such a frame can't be written,
because that would lose the column.

## Errors

A `DecodingError` says where the problem is and what is wrong. It never contains a value or a label, which can be
personal. An `EncodingError` does not contain the data frame.

## Differences from .NET

The [shared test data](https://github.com/axiotypic/axiotypic-swift/tree/main/test-data/axiotypic-dotnet) checks that
Swift accepts, rejects and writes what .NET does, except for these cases. None changes a value that .NET wrote.

- `Decodable` does not show repeated properties, or the order of properties. Swift accepts both, and .NET rejects them.
- A `Decimal` does not keep trailing zeros. Swift reads 12.50 and writes 12.5.
- Labels are read in alphabetical order.
- `JSONEncoder` and `JSONDecoder` take "é" and "e" with a combining accent to be one property. Swift rejects a set of
  labels that has both, and .NET accepts it. Columns and values can have both.
- `JSONDecoder` drops a fraction that is too small for a `Double`. In a column of whole numbers, Swift reads
  1.00000000000000001 as 1, and .NET rejects it.
- `JSONDecoder` rejects a number with an exponent that is out of range, such as 1e-400. .NET reads it as zero.
