import Foundation

/// Errors raised while reading or parsing a QuickTime / ISO base media file.
public enum MovieParseError: Error, Equatable, CustomStringConvertible {
    /// A read of `length` bytes at `offset` would run past the end of the data.
    case outOfBounds(offset: Int, length: Int)
    /// An atom declares a size that is smaller than its header or extends past its parent.
    case invalidAtomSize(type: String, offset: Int, size: UInt64)

    public var description: String {
        switch self {
        case let .outOfBounds(offset, length):
            return "unexpected end of data reading \(length) bytes at offset \(offset)"
        case let .invalidAtomSize(type, offset, size):
            return "atom '\(type)' at offset \(offset) has invalid size \(size)"
        }
    }
}

/// Bounds-checked big-endian reader over a block of bytes.
public struct ByteReader {
    /// The bytes being read.
    public let data: Data

    /// Creates a reader over `data` without copying it; offsets are relative to `data.startIndex`.
    /// - Parameter data: The bytes to read.
    public init(data: Data) {
        self.data = data
    }

    /// Total number of readable bytes.
    public var count: Int { data.count }

    /// Returns `length` bytes starting at `offset`.
    /// - Parameters:
    ///   - offset: Absolute byte offset.
    ///   - length: Number of bytes to return.
    /// - Returns: The requested bytes.
    /// - Throws: `MovieParseError.outOfBounds` when the range does not fit.
    public func bytes(at offset: Int, length: Int) throws -> Data {
        guard offset >= 0, length >= 0, offset <= data.count - length else {
            throw MovieParseError.outOfBounds(offset: offset, length: length)
        }
        let start: Data.Index = data.startIndex + offset
        return data.subdata(in: start..<start + length)
    }

    /// Reads an unsigned big-endian integer of `length` bytes (at most 8).
    /// - Parameters:
    ///   - offset: Absolute byte offset.
    ///   - length: Width of the integer in bytes.
    /// - Returns: The decoded value.
    /// - Throws: `MovieParseError.outOfBounds` when the range does not fit.
    public func uint(at offset: Int, length: Int) throws -> UInt64 {
        precondition((1...8).contains(length), "integer width must be 1...8 bytes")
        return try bytes(at: offset, length: length).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
    }

    /// Reads a big-endian `UInt8` at `offset`.
    public func uint8(at offset: Int) throws -> UInt8 { UInt8(try uint(at: offset, length: 1)) }

    /// Reads a big-endian `UInt16` at `offset`.
    public func uint16(at offset: Int) throws -> UInt16 { UInt16(try uint(at: offset, length: 2)) }

    /// Reads a big-endian `UInt32` at `offset`.
    public func uint32(at offset: Int) throws -> UInt32 { UInt32(try uint(at: offset, length: 4)) }

    /// Reads a big-endian `UInt64` at `offset`.
    public func uint64(at offset: Int) throws -> UInt64 { try uint(at: offset, length: 8) }

    /// Reads a signed big-endian `Int16` at `offset`.
    public func int16(at offset: Int) throws -> Int16 { Int16(bitPattern: try uint16(at: offset)) }

    /// Reads a signed big-endian 16.16 fixed-point number at `offset`.
    /// - Returns: The value as a `Double`.
    public func fixed16_16(at offset: Int) throws -> Double {
        Double(Int32(bitPattern: try uint32(at: offset))) / 65536.0
    }

    /// Reads a four-character code at `offset`, decoding each byte as ISO Latin-1 so codes such as `©swr` survive.
    /// - Returns: A four-character string.
    public func fourCC(at offset: Int) throws -> String {
        let raw: Data = try bytes(at: offset, length: 4)
        return String(raw.map { Character(Unicode.Scalar($0)) })
    }
}
