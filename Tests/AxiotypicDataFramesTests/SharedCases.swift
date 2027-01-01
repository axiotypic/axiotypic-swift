// Data that axiotypic-dotnet checks too. See test-data/axiotypic-dotnet/source.json.
import Foundation
import Testing

struct SharedCases: Decodable {
    let series: [SharedCase]
    let frames: [SharedCase]
    let limits: [SharedLimit]

    static let all: SharedCases = {
        do {
            return try JSONDecoder().decode(SharedCases.self, from: sharedData("json-cases.json"))
        } catch {
            fatalError("The shared cases can't be read: \(error)")
        }
    }()
}

struct SharedCase: Decodable, Sendable, CustomTestStringConvertible {
    let name: String
    let json: String
    /// What .NET writes, if that differs from `json`.
    let writes: String?
    let rejected: Bool?
    /// The frame without its columns of an unknown type, if that is why .NET rejects it.
    let withoutUnknown: String?

    var testDescription: String { name }
    var isAccepted: Bool { rejected != true }
}

/// A series with very many entries.
struct SharedLimit: Decodable, Sendable, CustomTestStringConvertible {
    let name: String
    /// The series, with `$` in place of the entries.
    let json: String
    /// One entry, with `#` in place of its number.
    let item: String
    let count: Int
    let rejected: Bool?

    var testDescription: String { name }

    var data: Data {
        let parts = item.split(separator: "#", omittingEmptySubsequences: false)
        let entries = (0..<count).map { parts.joined(separator: String($0)) }
        return Data(json.replacing("$", with: entries.joined(separator: ",")).utf8)
    }
}

func sharedData(_ name: String) throws -> Data {
    let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
    return try Data(contentsOf: root.appending(path: "test-data/axiotypic-dotnet").appending(path: name))
}

/// Any JSON, to compare what two texts mean.
///
/// Whole numbers and decimals are exact, and the sign of zero is lost.
enum JSONValue: Decodable, Equatable {
    case null
    case bool(Bool)
    case decimal(Decimal)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            // A decimal has a smaller range than a double.
            let isDecimal = value == 0 || (1e-60...1e60).contains(abs(value))
            self = isDecimal ? .decimal(try container.decode(Decimal.self)) : .double(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }
}
