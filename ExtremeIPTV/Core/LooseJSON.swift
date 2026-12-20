import Foundation

/// Xtream servers are inconsistent: the same field can arrive as "123", 123, 1.0, true or null,
/// depending on the server. `LooseString` reads any of those as text, so one odd field never
/// makes a whole list fail to load.
struct LooseString: Decodable {
    let value: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            value = nil
        } else if let s = try? c.decode(String.self) {
            value = s
        } else if let i = try? c.decode(Int64.self) {
            value = String(i)
        } else if let d = try? c.decode(Double.self) {
            value = (d == d.rounded() && abs(d) < 1e15) ? String(Int64(d)) : String(d)
        } else if let b = try? c.decode(Bool.self) {
            value = b ? "1" : "0"
        } else {
            value = nil   // an array or object where text was expected
        }
    }
}

/// A coding key made from any string, for objects whose keys are not known in advance
/// (for example the season numbers in get_series_info).
struct AnyKey: CodingKey {
    var stringValue: String
    var intValue: Int?
    init(_ s: String) { stringValue = s; intValue = nil }
    init?(stringValue: String) { self.init(stringValue) }
    init?(intValue: Int) { stringValue = String(intValue); self.intValue = intValue }
}

extension KeyedDecodingContainer {
    /// The field as text, whatever type the server used. Empty text counts as missing.
    func loose(_ key: Key) -> String? {
        guard let v = try? decodeIfPresent(LooseString.self, forKey: key),
              let s = v.value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !s.isEmpty else { return nil }
        return s
    }
}
