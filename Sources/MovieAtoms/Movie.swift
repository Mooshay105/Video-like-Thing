import Foundation

/// Seconds between the QuickTime epoch (1904-01-01 UTC) and the Unix epoch.
public let quickTimeEpochOffset: TimeInterval = 2_082_844_800

/// Contents of the `ftyp` atom.
public struct FileType: Equatable {
    /// Major brand, such as `qt  ` or `isom`.
    public let majorBrand: String
    /// Version of the major brand.
    public let minorVersion: UInt32
    /// Other brands the file claims to be compatible with.
    public let compatibleBrands: [String]
}

/// Summary of one track (`trak` atom).
public struct Track: Equatable {
    /// Track identifier from `tkhd`.
    public let id: UInt32
    /// Handler subtype from `hdlr`, such as `vide`, `soun` or `tmcd`.
    public let handler: String
    /// Readable handler name, or the track's `udta/name` when present.
    public let name: String?
    /// Sample description format, such as `avc1`, `hvc1` or `mp4a`.
    public let codec: String?
    /// Media time units per second, from `mdhd`.
    public let timescale: UInt32
    /// Media duration in `timescale` units, from `mdhd`.
    public let duration: UInt64
    /// ISO 639-2/T language code from `mdhd`, when encoded as one.
    public let language: String?
    /// Number of samples (frames for video, packets for audio).
    public let sampleCount: Int
    /// Sum of all sample durations from `stts`, in `timescale` units; 0 when the table is missing.
    public let sampleDuration: UInt64
    /// Presentation width in pixels, for visual tracks.
    public let width: Double?
    /// Presentation height in pixels, for visual tracks.
    public let height: Double?
    /// Audio channel count, for sound tracks.
    public let channels: Int?
    /// Audio sample rate in hertz, for sound tracks.
    public let sampleRate: Double?

    /// Media duration in seconds.
    public var durationSeconds: Double {
        timescale == 0 ? 0 : Double(duration) / Double(timescale)
    }

    /// Average frames per second, for video tracks with a known duration.
    public var frameRate: Double? {
        let seconds: Double = sampleDuration > 0 && timescale > 0 ? Double(sampleDuration) / Double(timescale) : durationSeconds
        guard handler == "vide", seconds > 0 else { return nil }
        return Double(sampleCount) / seconds
    }

    /// Readable media kind derived from `handler`.
    public var kind: String {
        switch handler {
        case "vide": return "video"
        case "soun": return "audio"
        case "tmcd": return "timecode"
        case "text", "sbtl", "subt", "clcp": return "text"
        case "meta", "mdta": return "metadata"
        case "hint": return "hint"
        default: return handler
        }
    }
}

/// A parsed QuickTime / MP4 movie.
public struct Movie: Equatable {
    /// Top-level atoms in file order.
    public let atoms: [Atom]
    /// File type information, when the file has an `ftyp` atom.
    public let fileType: FileType?
    /// Movie time units per second, from `mvhd`.
    public let timescale: UInt32
    /// Movie duration in `timescale` units, from `mvhd`.
    public let duration: UInt64
    /// Creation time, or `nil` when the file leaves it unset.
    public let creationDate: Date?
    /// Modification time, or `nil` when the file leaves it unset.
    public let modificationDate: Date?
    /// Tracks in file order.
    public let tracks: [Track]

    /// Movie duration in seconds.
    public var durationSeconds: Double {
        timescale == 0 ? 0 : Double(duration) / Double(timescale)
    }

    /// Number of top-level `moof` movie fragments; samples in them are not counted in `tracks`.
    public var fragmentCount: Int {
        atoms.filter { $0.type == "moof" }.count
    }
}

/// Errors raised when a file parses as atoms but is not a usable movie.
public enum MovieError: Error, Equatable, CustomStringConvertible {
    /// The file has no `moov` atom.
    case missingMovieAtom
    /// A required atom is missing from its parent.
    case missingAtom(String)

    public var description: String {
        switch self {
        case .missingMovieAtom:
            return "no 'moov' atom found; this does not look like a QuickTime or MP4 file"
        case let .missingAtom(type):
            return "required atom '\(type)' is missing"
        }
    }
}

extension Movie {
    /// Parses a movie from a file on disk. The file is memory-mapped, so large files are not copied into memory.
    /// - Parameter url: Location of the file.
    /// - Returns: The parsed movie.
    /// - Throws: File system errors, `MovieParseError` or `MovieError`.
    public init(contentsOf url: URL) throws {
        try self.init(data: Data(contentsOf: url, options: .alwaysMapped))
    }

    /// Parses a movie from raw bytes.
    /// - Parameter data: Entire file contents.
    /// - Returns: The parsed movie.
    /// - Throws: `MovieParseError` or `MovieError`.
    public init(data: Data) throws {
        let reader: ByteReader = ByteReader(data: data)
        let atoms: [Atom] = try AtomParser.parse(reader)
        guard let moov: Atom = atoms.first(where: { $0.type == "moov" }) else {
            throw MovieError.missingMovieAtom
        }
        guard let mvhd: Atom = moov.child("mvhd") else {
            throw MovieError.missingAtom("mvhd")
        }
        let header: TimeHeader = try TimeHeader(reader, at: mvhd.payloadOffset)
        self.atoms = atoms
        self.fileType = try atoms.first(where: { $0.type == "ftyp" }).map { try Movie.fileType(reader, $0) }
        self.timescale = header.timescale
        self.duration = header.duration
        self.creationDate = header.creation
        self.modificationDate = header.modification
        self.tracks = try moov.children("trak").map { try Movie.track(reader, $0) }
    }

    private static func fileType(_ reader: ByteReader, _ atom: Atom) throws -> FileType {
        let start: Int = atom.payloadOffset
        let brandCount: Int = max(0, (atom.payloadSize - 8) / 4)
        let brands: [String] = try (0..<brandCount).map { try reader.fourCC(at: start + 8 + $0 * 4) }
        return FileType(
            majorBrand: try reader.fourCC(at: start),
            minorVersion: try reader.uint32(at: start + 4),
            compatibleBrands: brands
        )
    }

    private static func track(_ reader: ByteReader, _ trak: Atom) throws -> Track {
        guard let tkhd: Atom = trak.child("tkhd") else { throw MovieError.missingAtom("tkhd") }
        guard let mdhd: Atom = trak.descendant(["mdia", "mdhd"]) else { throw MovieError.missingAtom("mdhd") }
        let stbl: Atom? = trak.descendant(["mdia", "minf", "stbl"])

        let tkhdStart: Int = tkhd.payloadOffset
        let tkhdVersion: UInt8 = try reader.uint8(at: tkhdStart)
        let idOffset: Int = tkhdVersion == 1 ? 20 : 12
        let sizeOffset: Int = tkhdVersion == 1 ? 88 : 76
        let trackWidth: Double = try reader.fixed16_16(at: tkhdStart + sizeOffset)
        let trackHeight: Double = try reader.fixed16_16(at: tkhdStart + sizeOffset + 4)

        let media: TimeHeader = try TimeHeader(reader, at: mdhd.payloadOffset)
        let handlerAtom: Atom? = trak.descendant(["mdia", "hdlr"])
        let handler: String = try handlerAtom.map { try reader.fourCC(at: $0.payloadOffset + 8) } ?? "????"
        let description: SampleDescription? = try stbl?.child("stsd").flatMap { try SampleDescription(reader, $0, handler: handler) }
        let isVisual: Bool = handler == "vide"

        return Track(
            id: try reader.uint32(at: tkhdStart + idOffset),
            handler: handler,
            name: try trackName(reader, trak) ?? handlerAtom.flatMap { try handlerName(reader, $0) },
            codec: description?.format,
            timescale: media.timescale,
            duration: media.duration,
            language: media.language,
            sampleCount: try stbl.map { try sampleCount(reader, $0) } ?? 0,
            sampleDuration: try stbl.map { try timeToSample(reader, $0).duration } ?? 0,
            width: isVisual ? (trackWidth > 0 ? trackWidth : description?.width) : nil,
            height: isVisual ? (trackHeight > 0 ? trackHeight : description?.height) : nil,
            channels: description?.channels,
            sampleRate: description?.sampleRate
        )
    }

    private static func sampleCount(_ reader: ByteReader, _ stbl: Atom) throws -> Int {
        if let sizes: Atom = stbl.child("stsz") ?? stbl.child("stz2") {
            return Int(try reader.uint32(at: sizes.payloadOffset + 8))
        }
        return try timeToSample(reader, stbl).count
    }

    private static func timeToSample(_ reader: ByteReader, _ stbl: Atom) throws -> (count: Int, duration: UInt64) {
        guard let stts: Atom = stbl.child("stts") else { return (0, 0) }
        let entries: Int = Int(try reader.uint32(at: stts.payloadOffset + 4))
        var count: Int = 0
        var duration: UInt64 = 0
        for index in 0..<entries {
            let entry: Int = stts.payloadOffset + 8 + index * 8
            let samples: UInt32 = try reader.uint32(at: entry)
            count += Int(samples)
            duration &+= UInt64(samples) &* UInt64(try reader.uint32(at: entry + 4))
        }
        return (count, duration)
    }

    private static func trackName(_ reader: ByteReader, _ trak: Atom) throws -> String? {
        guard let name: Atom = trak.descendant(["udta", "name"]), name.payloadSize > 0 else { return nil }
        return text(try reader.bytes(at: name.payloadOffset, length: name.payloadSize))
    }

    private static func handlerName(_ reader: ByteReader, _ hdlr: Atom) throws -> String? {
        let nameOffset: Int = 24
        guard hdlr.payloadSize > nameOffset else { return nil }
        let raw: Data = try reader.bytes(at: hdlr.payloadOffset + nameOffset, length: hdlr.payloadSize - nameOffset)
        if let length: UInt8 = raw.first, Int(length) == raw.count - 1, length > 0 {
            return text(raw.dropFirst())
        }
        return text(raw)
    }

    private static func text(_ raw: Data) -> String? {
        let trimmed: Data = Data(raw.prefix { $0 != 0 })
        let value: String = String(decoding: trimmed, as: UTF8.self).trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }
}

/// Fields shared by the `mvhd` and `mdhd` atoms.
struct TimeHeader {
    /// Creation time, or `nil` when unset.
    let creation: Date?
    /// Modification time, or `nil` when unset.
    let modification: Date?
    /// Time units per second.
    let timescale: UInt32
    /// Duration in `timescale` units.
    let duration: UInt64
    /// Packed ISO 639-2/T language, only meaningful for `mdhd`.
    let language: String?

    init(_ reader: ByteReader, at start: Int) throws {
        let isLong: Bool = try reader.uint8(at: start) == 1
        let field: Int = isLong ? 8 : 4
        let creationRaw: UInt64 = try reader.uint(at: start + 4, length: field)
        let modificationRaw: UInt64 = try reader.uint(at: start + 4 + field, length: field)
        let timescaleOffset: Int = start + 4 + 2 * field
        creation = TimeHeader.date(creationRaw)
        modification = TimeHeader.date(modificationRaw)
        timescale = try reader.uint32(at: timescaleOffset)
        duration = try reader.uint(at: timescaleOffset + 4, length: field)
        let packed: UInt16? = try? reader.uint16(at: timescaleOffset + 4 + field)
        language = packed.flatMap(TimeHeader.language)
    }

    static func date(_ raw: UInt64) -> Date? {
        raw == 0 ? nil : Date(timeIntervalSince1970: TimeInterval(raw) - quickTimeEpochOffset)
    }

    static func language(_ packed: UInt16) -> String? {
        guard packed >= 0x400, packed != 0x7FFF else { return nil }
        let letters: [UInt16] = [(packed >> 10) & 0x1F, (packed >> 5) & 0x1F, packed & 0x1F]
        guard letters.allSatisfy({ (1...26).contains($0) }) else { return nil }
        return String(letters.map { Character(Unicode.Scalar(UInt8($0 + 0x60))) })
    }
}

/// The first entry of an `stsd` atom.
struct SampleDescription {
    /// Sample format, such as `avc1` or `mp4a`.
    let format: String
    /// Coded width, for video entries.
    let width: Double?
    /// Coded height, for video entries.
    let height: Double?
    /// Channel count, for sound entries.
    let channels: Int?
    /// Sample rate in hertz, for sound entries.
    let sampleRate: Double?

    init?(_ reader: ByteReader, _ stsd: Atom, handler: String) throws {
        guard stsd.payloadSize >= 16, try reader.uint32(at: stsd.payloadOffset + 4) > 0 else { return nil }
        let entry: Int = stsd.payloadOffset + 8
        format = try reader.fourCC(at: entry + 4)
        var width: Double?
        var height: Double?
        var channels: Int?
        var sampleRate: Double?
        switch handler {
        case "vide":
            width = Double(try reader.uint16(at: entry + 32))
            height = Double(try reader.uint16(at: entry + 34))
        case "soun":
            if try reader.uint16(at: entry + 16) == 2 {
                sampleRate = Double(bitPattern: try reader.uint64(at: entry + 40))
                channels = Int(try reader.uint32(at: entry + 48))
            } else {
                channels = Int(try reader.uint16(at: entry + 24))
                sampleRate = Double(try reader.uint32(at: entry + 32)) / 65536.0
            }
        default:
            break
        }
        self.width = width
        self.height = height
        self.channels = channels
        self.sampleRate = sampleRate
    }
}
