import Foundation

/// Builds the human-readable text the command-line tool prints.
public enum Report {
    /// Formats a movie's file type, duration, dates and tracks.
    /// - Parameters:
    ///   - movie: The parsed movie.
    ///   - name: File name shown on the first line.
    /// - Returns: Multi-line summary text without a trailing newline.
    public static func summary(of movie: Movie, name: String) -> String {
        var lines: [String] = ["File: \(name)"]
        if let fileType: FileType = movie.fileType {
            let compatible: String = fileType.compatibleBrands.map(quoted).joined(separator: ", ")
            lines.append("Brand: \(quoted(fileType.majorBrand)) version \(fileType.minorVersion)" + (compatible.isEmpty ? "" : ", compatible: \(compatible)"))
        }
        lines.append("Duration: \(timecode(movie.durationSeconds)) (\(movie.duration) / \(movie.timescale))")
        lines.append("Created: \(date(movie.creationDate))")
        lines.append("Modified: \(date(movie.modificationDate))")
        if movie.fragmentCount > 0 {
            lines.append("Fragments: \(movie.fragmentCount) (track figures below cover only samples indexed in 'moov')")
        }
        lines.append("Tracks: \(movie.tracks.count)")
        for track in movie.tracks {
            lines.append("  Track \(track.id): \(trackLine(track))")
        }
        return lines.joined(separator: "\n")
    }

    /// Formats a tree of atoms, one per line, indented by depth.
    /// - Parameter atoms: Atoms to print, usually `Movie.atoms`.
    /// - Returns: Multi-line tree text without a trailing newline.
    public static func tree(of atoms: [Atom]) -> String {
        var lines: [String] = []
        func walk(_ atoms: [Atom], depth: Int) {
            for atom in atoms {
                let indent: String = String(repeating: "  ", count: depth)
                lines.append("\(indent)\(quoted(atom.type)) offset \(atom.offset), size \(atom.size)")
                walk(atom.children, depth: depth + 1)
            }
        }
        walk(atoms, depth: 0)
        return lines.joined(separator: "\n")
    }

    /// Formats seconds as `HH:MM:SS.mmm`.
    /// - Parameter seconds: Non-negative duration.
    /// - Returns: The formatted duration.
    public static func timecode(_ seconds: Double) -> String {
        let millis: Int = Int((max(0, seconds) * 1000).rounded())
        let hours: Int = millis / 3_600_000
        let minutes: Int = millis / 60_000 % 60
        let secs: Int = millis / 1000 % 60
        return String(format: "%02d:%02d:%02d.%03d", hours, minutes, secs, millis % 1000)
    }

    private static func trackLine(_ track: Track) -> String {
        var parts: [String] = [track.kind]
        if let codec: String = track.codec { parts.append(codec.trimmingCharacters(in: .whitespaces)) }
        if let width: Double = track.width, let height: Double = track.height, width > 0, height > 0 {
            parts.append("\(number(width))x\(number(height))")
        }
        if let rate: Double = track.frameRate { parts.append("\(number(rate)) fps") }
        if let channels: Int = track.channels { parts.append("\(channels) ch") }
        if let rate: Double = track.sampleRate { parts.append("\(number(rate)) Hz") }
        parts.append("\(track.sampleCount) samples")
        parts.append(timecode(track.durationSeconds))
        if let language: String = track.language { parts.append(language) }
        if let name: String = track.name { parts.append("\"\(name)\"") }
        return parts.joined(separator: ", ")
    }

    private static func number(_ value: Double) -> String {
        value.isFinite && abs(value) < 1e15 && value == value.rounded() ? String(Int(value)) : String(format: "%.3f", value)
    }

    private static func quoted(_ code: String) -> String {
        "'\(code)'"
    }

    private static func date(_ value: Date?) -> String {
        guard let value: Date = value else { return "not set" }
        return ISO8601DateFormatter().string(from: value)
    }
}
