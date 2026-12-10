import Foundation

/// A whole-number field read from a `.chipsong` file that may hold it as a
/// fraction. `64.5` is rounded half away from zero (to 65) and left for
/// `normalize` to pull into range, exactly as an out-of-range whole number
/// is, rather than failing the whole import over one decimal point.
/// Anything that isn't a number still fails, and so does a number too big
/// for an `Int` even after rounding.
struct LenientInt: Decodable {
    let value: Int

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let whole = try? c.decode(Int.self) {
            value = whole
            return
        }
        let number = try c.decode(Double.self)
        guard let rounded = Int(exactly: number.rounded()) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "\(number) does not fit in Int")
        }
        value = rounded
    }
}

extension KeyedDecodingContainer {
    func decodeLenientInt(forKey key: Key) throws -> Int {
        try decode(LenientInt.self, forKey: key).value
    }

    func decodeLenientIntIfPresent(forKey key: Key) throws -> Int? {
        try decodeIfPresent(LenientInt.self, forKey: key)?.value
    }

    func decodeLenientIntsIfPresent(forKey key: Key) throws -> [Int]? {
        try decodeIfPresent([LenientInt].self, forKey: key)?.map(\.value)
    }

    func decodeLenientIntRowsIfPresent(forKey key: Key) throws -> [[Int]]? {
        try decodeIfPresent([[LenientInt]].self, forKey: key)?.map { $0.map(\.value) }
    }
}
