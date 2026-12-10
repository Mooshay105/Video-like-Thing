import Foundation

/// One atom (box) in a QuickTime / ISO base media file.
public struct Atom: Equatable {
    /// Four-character atom type, such as `moov` or `trak`.
    public let type: String
    /// Absolute offset of the atom's first header byte.
    public let offset: Int
    /// Header length in bytes: 8, or 16 when a 64-bit size is used.
    public let headerSize: Int
    /// Total atom length in bytes, header included.
    public let size: Int
    /// Parsed child atoms; empty for leaf atoms.
    public let children: [Atom]

    /// Absolute offset of the first payload byte.
    public var payloadOffset: Int { offset + headerSize }
    /// Payload length in bytes.
    public var payloadSize: Int { size - headerSize }

    /// Returns the first direct child of the given type.
    /// - Parameter type: Four-character type to look for.
    /// - Returns: The child, or `nil` when there is none.
    public func child(_ type: String) -> Atom? {
        children.first { $0.type == type }
    }

    /// Returns all direct children of the given type.
    /// - Parameter type: Four-character type to look for.
    /// - Returns: The matching children in file order.
    public func children(_ type: String) -> [Atom] {
        children.filter { $0.type == type }
    }

    /// Follows a path of child types, such as `["mdia", "minf", "stbl"]`.
    /// - Parameter path: Types to descend through, in order.
    /// - Returns: The atom at the end of the path, or `nil` if any step is missing.
    public func descendant(_ path: [String]) -> Atom? {
        path.reduce(Optional(self)) { $0?.child($1) }
    }
}

/// Splits raw bytes into a tree of atoms.
public enum AtomParser {
    /// Atom types whose payload is entirely a sequence of child atoms.
    public static let containerTypes: Set<String> = [
        "moov", "trak", "mdia", "minf", "stbl", "dinf", "edts", "udta",
        "mvex", "moof", "traf", "mfra", "tref", "gmhd", "clip", "matt", "imap",
    ]

    /// Parses every atom in `reader` between `start` and `end`.
    /// - Parameters:
    ///   - reader: Source of the bytes.
    ///   - start: First offset to parse; defaults to the beginning.
    ///   - end: Offset to stop at; defaults to the end of the data.
    /// - Returns: The atoms found, with containers parsed recursively.
    /// - Throws: `MovieParseError` when an atom header is truncated or its size is invalid.
    public static func parse(_ reader: ByteReader, from start: Int = 0, to end: Int? = nil) throws -> [Atom] {
        let limit: Int = end ?? reader.count
        var atoms: [Atom] = []
        var offset: Int = start
        while offset < limit {
            if limit - offset < 8 {
                if try reader.uint(at: offset, length: limit - offset) == 0 {
                    break
                }
                throw MovieParseError.outOfBounds(offset: offset, length: 8)
            }
            let atom: Atom = try parseAtom(reader, at: offset, limit: limit)
            atoms.append(atom)
            offset += atom.size
        }
        return atoms
    }

    private static func parseAtom(_ reader: ByteReader, at offset: Int, limit: Int) throws -> Atom {
        let declared: UInt32 = try reader.uint32(at: offset)
        let type: String = try reader.fourCC(at: offset + 4)
        var headerSize: Int = 8
        var size: UInt64 = UInt64(declared)
        if declared == 1 {
            size = try reader.uint64(at: offset + 8)
            headerSize = 16
        } else if declared == 0 {
            size = UInt64(limit - offset)
        }
        guard size >= UInt64(headerSize), size <= UInt64(limit - offset) else {
            throw MovieParseError.invalidAtomSize(type: type, offset: offset, size: size)
        }
        let atomSize: Int = Int(size)
        let children: [Atom] = try parseChildren(reader, type: type, offset: offset, headerSize: headerSize, size: atomSize)
        return Atom(type: type, offset: offset, headerSize: headerSize, size: atomSize, children: children)
    }

    private static func parseChildren(_ reader: ByteReader, type: String, offset: Int, headerSize: Int, size: Int) throws -> [Atom] {
        let payloadStart: Int = offset + headerSize
        let payloadEnd: Int = offset + size
        if containerTypes.contains(type) {
            return try parse(reader, from: payloadStart, to: payloadEnd)
        }
        if type == "meta", payloadEnd - payloadStart >= 12 {
            let isFullBox: Bool = try reader.uint32(at: payloadStart) == 0
            return try parse(reader, from: isFullBox ? payloadStart + 4 : payloadStart, to: payloadEnd)
        }
        return []
    }
}
