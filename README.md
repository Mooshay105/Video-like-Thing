# Video-like Thing

A small Swift tool and library that reads QuickTime (`.mov`) and MP4 (`.mp4`, `.m4a`, `.m4v`) files and prints what is inside them, without any third-party dependencies.

## Usage

```sh
swift run "Video-like Thing" test.mov
swift run "Video-like Thing" --tree test.mov
./run.sh               # same as the first line
./run.sh --tree a.mp4 b.mov
```

Example output:

```
File: test.mov
Brand: 'qt  ' version 512, compatible: 'qt  '
Duration: 00:00:09.100 (9100 / 1000)
Created: not set
Modified: not set
Tracks: 2
  Track 1: video, avc1, 1280x720, 30 fps, 272 samples, 00:00:09.100, "VideoHandler"
  Track 2: audio, mp4a, 2 ch, 48000 Hz, 422 samples, 00:00:09.003, "simple_aac"
```

`--tree` adds every atom with its offset and size. Several files can be given at once. The exit code is 0 on success, 1 if any file could not be parsed and 2 for bad arguments.

## What it reads

- `ftyp`: major brand, version and compatible brands.
- `mvhd`: movie timescale, duration, creation and modification dates (QuickTime 1904 epoch, version 0 and 1 headers).
- Per track (`trak`): `tkhd` id and display size, `mdhd` timescale, duration and language, `hdlr` media type and name, the first `stsd` sample description (codec, coded size, channels, sample rate), `stsz`/`stts` sample counts, and the average frame rate for video.
- Atoms with 32-bit, 64-bit (`size == 1`) and to-end-of-file (`size == 0`) sizes. Files are memory-mapped, so large files are fine.
- Fragmented MP4 is detected and the number of `moof` fragments is reported; samples inside fragments are not counted.

## Library

The `MovieAtoms` library target can be used on its own:

```swift
import MovieAtoms

let movie = try Movie(contentsOf: URL(fileURLWithPath: "test.mov"))
for track in movie.tracks {
    print(track.kind, track.codec ?? "?", track.sampleCount)
}
```

## Development

```sh
swift build
swift test
```

`test.mov` is the sample file used by the tests.
