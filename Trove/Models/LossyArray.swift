import Foundation

/// Decodes an array element-by-element, dropping any element that fails to
/// decode instead of failing the whole array. Addons are third-party HTTP
/// servers with no schema enforcement -- one malformed `meta` or `stream`
/// entry shouldn't blank out an entire catalog/stream list.
@propertyWrapper
struct LossyArray<Element: Decodable & Sendable>: Decodable, Sendable {
    var wrappedValue: [Element]

    init(wrappedValue: [Element]) {
        self.wrappedValue = wrappedValue
    }

    init(from decoder: Decoder) throws {
        var items: [Element] = []
        var container = try decoder.unkeyedContainer()
        while !container.isAtEnd {
            if let item = try? container.decode(Element.self) {
                items.append(item)
            } else {
                _ = try? container.decode(EmptyDecodable.self) // advance past the bad element
            }
        }
        wrappedValue = items
    }

    private struct EmptyDecodable: Decodable {}
}

/// A string field some addons send as a number (e.g. `imdbRating: 8.4`).
struct LossyString: Decodable, Hashable {
    let value: String

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let string = try? container.decode(String.self) {
            value = string
        } else if let double = try? container.decode(Double.self) {
            value = String(double)
        } else if let int = try? container.decode(Int.self) {
            value = String(int)
        } else {
            value = ""
        }
    }
}
