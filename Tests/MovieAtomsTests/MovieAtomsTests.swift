import Foundation
import XCTest
@testable import MovieAtoms

/// Location of the sample movie checked in at the repository root.
let sampleMovieURL: URL = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .appendingPathComponent("test.mov")

func be32(_ value: UInt32) -> Data {
    Data([UInt8(value >> 24 & 0xFF), UInt8(value >> 16 & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)])
}

func be64(_ value: UInt64) -> Data {
    be32(UInt32(value >> 32)) + be32(UInt32(value & 0xFFFF_FFFF))
}

func atom(_ type: String, _ payload: Data = Data()) -> Data {
    be32(UInt32(8 + payload.count)) + Data(type.utf8) + payload
}

final class ByteReaderTests: XCTestCase {
    func testReadsBigEndianIntegers() throws {
        let reader: ByteReader = ByteReader(data: Data([0x01, 0x02, 0x03, 0x04, 0xFF, 0xFE, 0x00, 0x01]))
        XCTAssertEqual(try reader.uint16(at: 0), 0x0102)
        XCTAssertEqual(try reader.uint32(at: 0), 0x0102_0304)
        XCTAssertEqual(try reader.uint64(at: 0), 0x0102_0304_FFFE_0001)
        XCTAssertEqual(try reader.int16(at: 4), -2)
    }

    func testReadingPastEndThrows() {
        let reader: ByteReader = ByteReader(data: Data([0, 0, 0]))
        XCTAssertThrowsError(try reader.uint32(at: 0)) { error in
            XCTAssertEqual(error as? MovieParseError, .outOfBounds(offset: 0, length: 4))
        }
    }

    func testFourCCKeepsLatin1Bytes() throws {
        let reader: ByteReader = ByteReader(data: Data([0xA9, 0x73, 0x77, 0x72]))
        XCTAssertEqual(try reader.fourCC(at: 0), "\u{A9}swr")
    }

    func testReaderRebasesSlicedData() throws {
        let sliced: Data = Data([9, 9, 0xAB, 0xCD]).dropFirst(2)
        XCTAssertEqual(try ByteReader(data: sliced).uint16(at: 0), 0xABCD)
    }
}

final class AtomParserTests: XCTestCase {
    func testParsesNestedContainers() throws {
        let data: Data = atom("moov", atom("trak", atom("tkhd", Data(count: 4)))) + atom("free")
        let atoms: [Atom] = try AtomParser.parse(ByteReader(data: data))
        XCTAssertEqual(atoms.map(\.type), ["moov", "free"])
        XCTAssertEqual(atoms[0].descendant(["trak", "tkhd"])?.payloadSize, 4)
    }

    func testParsesExtendedSize() throws {
        let payload: Data = Data(repeating: 7, count: 5)
        let data: Data = be32(1) + Data("mdat".utf8) + be64(UInt64(16 + payload.count)) + payload + atom("free")
        let atoms: [Atom] = try AtomParser.parse(ByteReader(data: data))
        XCTAssertEqual(atoms.map(\.type), ["mdat", "free"])
        XCTAssertEqual(atoms[0].headerSize, 16)
        XCTAssertEqual(atoms[0].payloadSize, 5)
    }

    func testZeroSizeRunsToEnd() throws {
        let data: Data = atom("ftyp", Data(count: 4)) + be32(0) + Data("mdat".utf8) + Data(count: 10)
        let atoms: [Atom] = try AtomParser.parse(ByteReader(data: data))
        XCTAssertEqual(atoms.last?.type, "mdat")
        XCTAssertEqual(atoms.last?.size, 18)
    }

    func testIgnoresZeroTerminatorInsideUserData() throws {
        let data: Data = atom("udta", atom("name", Data("x".utf8)) + be32(0))
        let atoms: [Atom] = try AtomParser.parse(ByteReader(data: data))
        XCTAssertEqual(atoms[0].children.map(\.type), ["name"])
    }

    func testOversizedAtomThrows() {
        let data: Data = be32(100) + Data("moov".utf8)
        XCTAssertThrowsError(try AtomParser.parse(ByteReader(data: data))) { error in
            XCTAssertEqual(error as? MovieParseError, .invalidAtomSize(type: "moov", offset: 0, size: 100))
        }
    }

    func testUndersizedAtomThrows() {
        let data: Data = be32(4) + Data("free".utf8)
        XCTAssertThrowsError(try AtomParser.parse(ByteReader(data: data)))
    }
}

final class MovieTests: XCTestCase {
    func testMissingMovieAtomThrows() {
        XCTAssertThrowsError(try Movie(data: atom("ftyp", Data("qt  ".utf8) + be32(0)))) { error in
            XCTAssertEqual(error as? MovieError, .missingMovieAtom)
        }
    }

    func testDecodesDatesAndLanguage() {
        XCTAssertNil(TimeHeader.date(0))
        XCTAssertEqual(TimeHeader.date(2_082_844_800), Date(timeIntervalSince1970: 0))
        XCTAssertEqual(TimeHeader.language(0x55C4), "und")
        XCTAssertEqual(TimeHeader.language(0x15C7), "eng")
        XCTAssertNil(TimeHeader.language(0))
    }

    func testSampleMovieMatchesFFprobe() throws {
        let movie: Movie = try Movie(contentsOf: sampleMovieURL)
        XCTAssertEqual(movie.fileType?.majorBrand, "qt  ")
        XCTAssertEqual(movie.fileType?.minorVersion, 512)
        XCTAssertEqual(movie.atoms.map(\.type), ["ftyp", "wide", "mdat", "moov"])
        XCTAssertEqual(movie.durationSeconds, 9.1, accuracy: 0.001)
        XCTAssertNil(movie.creationDate)
        XCTAssertEqual(movie.tracks.count, 2)

        let video: Track = movie.tracks[0]
        XCTAssertEqual(video.kind, "video")
        XCTAssertEqual(video.codec, "avc1")
        XCTAssertEqual(video.width, 1280)
        XCTAssertEqual(video.height, 720)
        XCTAssertEqual(video.sampleCount, 272)
        XCTAssertEqual(video.timescale, 15360)
        XCTAssertEqual(try XCTUnwrap(video.frameRate), 30, accuracy: 0.0001)

        let audio: Track = movie.tracks[1]
        XCTAssertEqual(audio.kind, "audio")
        XCTAssertEqual(audio.codec, "mp4a")
        XCTAssertEqual(audio.channels, 2)
        XCTAssertEqual(audio.sampleRate, 48000)
        XCTAssertEqual(audio.sampleCount, 422)
        XCTAssertEqual(audio.durationSeconds, 9.002667, accuracy: 0.0001)
        XCTAssertNil(audio.frameRate)
    }

    func testTruncatedSampleMovieThrows() throws {
        let data: Data = try Data(contentsOf: sampleMovieURL)
        XCTAssertThrowsError(try Movie(data: data.prefix(data.count - 100)))
    }
}

final class ReportTests: XCTestCase {
    func testTimecode() {
        XCTAssertEqual(Report.timecode(0), "00:00:00.000")
        XCTAssertEqual(Report.timecode(3725.5), "01:02:05.500")
    }

    func testSummaryOfSampleMovie() throws {
        let movie: Movie = try Movie(contentsOf: sampleMovieURL)
        let summary: String = Report.summary(of: movie, name: "test.mov")
        XCTAssertTrue(summary.contains("Track 1: video, avc1, 1280x720, 30 fps, 272 samples"), summary)
        XCTAssertTrue(summary.contains("Track 2: audio, mp4a, 2 ch, 48000 Hz, 422 samples"), summary)
        XCTAssertTrue(summary.contains("Created: not set"), summary)
    }

    func testTreeIndentsChildren() throws {
        let atoms: [Atom] = try AtomParser.parse(ByteReader(data: atom("moov", atom("mvhd"))))
        XCTAssertEqual(Report.tree(of: atoms), "'moov' offset 0, size 16\n  'mvhd' offset 8, size 8")
    }
}

final class FragmentTests: XCTestCase {
    func testCountsMovieFragments() throws {
        let mvhd: Data = atom("mvhd", Data(count: 4 + 8) + be32(1000) + be32(0) + Data(count: 80))
        let data: Data = atom("moov", mvhd + atom("mvex")) + atom("moof", atom("mfhd", Data(count: 8))) + atom("mdat") + atom("moof") + atom("mdat")
        let movie: Movie = try Movie(data: data)
        XCTAssertEqual(movie.fragmentCount, 2)
        XCTAssertEqual(movie.timescale, 1000)
        XCTAssertTrue(Report.summary(of: movie, name: "f.mp4").contains("Fragments: 2 ("))
    }
}
