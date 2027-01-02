# ``AxiotypicValues``

Dates and times that keep the precision and offset of the .NET ones.

## Overview

A Foundation `Date` is an instant. It can't hold a day without a time zone, or the offset that a time was recorded with.
These types can.

| Type | What it holds | JSON |
| --- | --- | --- |
| ``CalendarDate`` | A day, such as a date of birth | `"2026-12-30"` |
| ``DateTime`` | A date and time to 100 nanoseconds, which can have an offset from UTC | `"2026-12-30T09:30:00.5+01:00"` |
| ``Timestamp`` | An instant in UTC, to the millisecond | `0` in a data frame for the start of 1970 |

`Timestamp` has no `Codable` conformance. In a `datetime64` column, `AxiotypicDataFrames` reads and writes the number of
milliseconds since 1970-01-01 at midnight UTC. Earlier instants have negative values.

```swift
import AxiotypicValues

let date = CalendarDate(year: 2024, month: 2, day: 29)  // nil if the calendar has no such day
let time = DateTime("2026-12-30T09:30:00+01:00")
let offset = time?.offsetMinutes  // 60
let epoch = Timestamp(millisecondsSince1970: 0)?.date  // A Foundation Date
```

Each type covers the years 1 to 9999, as .NET does. An initializer returns `nil` for a value outside that range or for
text in another form.
