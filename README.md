# SPFKMetadata

[![Version](https://img.shields.io/github/v/tag/ryanfrancesconi/spfk-metadata)](https://github.com/ryanfrancesconi/spfk-metadata/tags)
[![Swift](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fryanfrancesconi%2Fspfk-metadata%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/ryanfrancesconi/spfk-metadata)
[![Platforms](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fryanfrancesconi%2Fspfk-metadata%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/ryanfrancesconi/spfk-metadata)

Reads and writes the metadata stored inside media files: tags and rating, embedded artwork,
markers and chapters, and BEXT and iXML chunks. It is built on
[TagLib](https://github.com/taglib/taglib), through
[spfk-taglib](https://github.com/ryanfrancesconi/spfk-taglib), and Core Audio, and supports MP3,
WAV, AIFF, CAF, FLAC, Ogg, Opus, MP4, M4A, Matroska and WebM.

![SPFKMetadata-logo-03-256](https://github.com/user-attachments/assets/1ad2a41c-5f4f-458f-9488-b916d355506e)

## Features

- Tags under one key vocabulary across ID3, MP4, Xiph, APE, ASF, RIFF INFO, CAF `info` and Matroska
- Ratings of 1 to 5 stars, written in each container's own convention
- Front cover artwork, read and written without changing the file's other pictures
- Markers and chapters
- BEXT and iXML in WAV chunks and FLAC APPLICATION blocks, and in a CAF's iXML chunk
- A stored XMP packet, kept, replaced or removed as bytes
- `StoredAudioMetadata` reads each container apart, a WAV's ID3 tag and INFO list separately,
  and a CAF's ID3 tag and `info` strings
- `MetaAudioFileDescription` parses all of the above into one `Codable` value and saves only the
  parts marked as changed

## Usage

```swift
var tags = try TagProperties(url: url)
tags[.title] = "New Title"
try tags.save(to: url)
```

```swift
var description = try await MetaAudioFileDescription(parsing: url)
description.tagProperties[.title] = "New Title"
try description.save(dirtyFlags: [.tags])
```

## CAF

Apple's specification defines a place for only some of what a CAF can be given, and TagLib does not
read the format, so this package reads and writes the chunks itself:

- `info` holds each tag Apple defines a key for. Strings under any other key are read into
  `riffInfoFields`, as a WAV's unmapped INFO fields are, and are never copied into the ID3 tag.
- `ID3 ` holds the whole tag as ID3v2.4: every tag again, custom tags, the rating, the front cover
  and the XMP packet. The specification allows an application its own chunk but does not define this
  one, so storing it is this package's own convention. Core Audio does not interpret it, and do not
  expect other software to: the only other `ID3 ` chunks we have found in CAFs are Amadeus Pro's.
- `iXML` holds the iXML document, and BEXT as that document's `<BEXT>` element. There is no `bext`
  chunk, since the specification reserves lowercase chunk names for Apple.
- `mark`, `regn` and `strg` hold the markers, one with a duration as a region. Markers another
  application typed for its own use are kept and not listed.

Where `info` and `ID3 ` disagree, ID3 wins.

A save writes only the metadata chunks, in place, without moving the audio. It refuses a file it
could damage, leaving it as it was: an unfinished recording, one whose chunks are malformed, or one
on a disk without room for the new chunks.
Software that writes a new file from a CAF, Core Audio included, can leave these chunks out.

### Apple Loops

Logic Pro and GarageBand keep a loop's genre, key, time signature, category, subcategory, descriptors
and beat count in a chunk of their own. Each is read where the file has no tag of its own, and an
edit is written both there and to the file's tags, with two exceptions:

- The time signature and beat count in the chunk are never changed, since the loop's tempo follows
  them.
- In a loop holding MIDI the chunk is written only where it can keep its place in the file. Logic Pro
  imports the loop as audio when it moves.

The file's own tags take the edit in either case, and `save(dirtyFlags:)` returns
`MetadataSaveNote.appleLoopNotUpdated` so the caller can say that Logic Pro still shows the old value.

## Concurrency

Swift 6 language mode with strict concurrency checking.

- Parsing a `MetaAudioFileDescription` is `async`; reading `TagProperties` and every save are
  synchronous and do their file I/O on the calling thread, so keep them off the main actor.
- The TagLib bridge keeps no shared state: each call opens the file, works on it and closes it
  before returning, so different files can be read and written concurrently. Saves to the same file
  are not coordinated; serialize them per file.

## Notes

- A save writes only what its dirty flags name. A part that could not be read is never written
  back empty, and a save that left something out throws `MetadataError.incompleteSave`.
- Writing an empty marker set does not clear a file's markers. Use
  `EmbeddedAudioMarkers.removeAll(from:fileType:)`.
- A save that has to move the audio may write the file to a sibling and swap it in, which gives the
  file a new file ID.
- The value types are in
  [spfk-metadata-base](https://github.com/ryanfrancesconi/spfk-metadata-base), which this package
  re-exports.

## About

[Spongefork](https://spongefork.com) is a small software studio in Portland, Oregon. Founded in [1999](https://spongefork.com/history/) by musician and developer [Ryan Francesconi](https://ryanfrancesconi.com/), Spongefork began as a live audio improvisation instrument of the same name. From 2026, it returns as a home for media tools and experiments for anyone curating collections of sound, photos or video. Alongside the apps, Spongefork shares open source components on [GitHub](https://github.com/ryanfrancesconi).
