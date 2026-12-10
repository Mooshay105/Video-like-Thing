import Foundation
import MovieAtoms

let usage: String = """
    Usage: Video-like Thing [--tree] <file.mov|file.mp4>...

    Prints a summary of each QuickTime / MP4 file: brand, duration, dates and tracks.

    Options:
      --tree      Also print every atom with its offset and size.
      -h, --help  Show this help.
    """

func writeError(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

var showTree: Bool = false
var paths: [String] = []
for argument in CommandLine.arguments.dropFirst() {
    switch argument {
    case "-h", "--help":
        print(usage)
        exit(0)
    case "--tree":
        showTree = true
    case let option where option.hasPrefix("-") && option != "-":
        writeError("Unknown option: \(option)\n\n\(usage)")
        exit(2)
    default:
        paths.append(argument)
    }
}

if paths.isEmpty {
    writeError(usage)
    exit(2)
}

var failed: Bool = false
var printedAny: Bool = false
for path in paths {
    do {
        let movie: Movie = try Movie(contentsOf: URL(fileURLWithPath: path))
        if printedAny { print("") }
        printedAny = true
        print(Report.summary(of: movie, name: path))
        if showTree {
            print("Atoms:")
            print(Report.tree(of: movie.atoms))
        }
    } catch let error as CustomStringConvertible where error is MovieParseError || error is MovieError {
        writeError("\(path): \(error.description)")
        failed = true
    } catch {
        writeError("\(path): \(error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines))")
        failed = true
    }
}
exit(failed ? 1 : 0)
