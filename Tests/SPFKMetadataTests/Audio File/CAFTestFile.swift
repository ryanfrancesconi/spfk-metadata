// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

import Foundation
import SPFKMetadataBase
import SPFKMetadataC
import SPFKTesting
import Testing

@testable import SPFKMetadata

/// A CAF holding every component, with the tags split over `info` and ID3.
enum CAFTestFile {
    static let bext: BEXTDescription = {
        var bext = BEXTDescription()
        bext.version = 2
        bext.sequenceDescription = "Stored description"
        bext.originator = "Stored originator"
        bext.timeReferenceLow = 48000
        bext.timeReferenceHigh = 0
        bext.loudnessDescription.loudnessIntegrated = -23.5
        bext.sampleRate = 48000
        return bext
    }()

    static let info = [
        "title": "Info title", "artist": "Info artist", "recorded date": "2026-12-29", "source bit depth": "I24",
        "time signature": "3/4", "Mood": "Dark", ".private": "Hidden",
    ]

    static let id3 = ["TITLE": "ID3 title", "DATE": "2026", "RATING": "3", "CUSTOM": "ID3 custom"]

    /// Written through `CAFFileC`, whose own tests check it.
    static func tag(_ url: URL) throws {
        var source = MetaAudioFileDescription(url: url, fileType: .caf)
        source.bextDescription = bext
        var ixml = IXMLMetadata(from: source)
        ixml.scene = "Stored scene"

        let picture = try SafetyNetSetup.picture(TestBundleResources.shared.sharksandwich)
        picture.pictureType = "Front Cover"

        let file = CAFFileC(path: url.path)
        try #require(file.load())
        for name in file.infoDictionary.allKeys { file.infoDictionary[name] = "" }
        file.infoDictionary.addEntries(from: info)
        file.id3Properties = NSMutableDictionary(dictionary: id3)
        file.tagPicture = TagPicture(picture: picture)
        file.iXML = ixml.xml
        file.xmpPacket = SafetyNetSetup.packet
        file.xmpNeedsSave = true
        file.markers = [AudioMarker(name: "Point {\"c\":\"FF0000FF\"}", time: 0.25, sampleRate: 48000, markerID: -1)]
        file.regions = [ChapterMarker(name: "Range", startTime: 0.5, endTime: 1.5)]
        try #require(file.save())
    }

    /// The strings Logic Pro writes, in its order.
    static let loop = [
        ("subcategory", "Synthetic Bass"), ("category", "Bass"), ("key signature", "Ab"), ("time signature", "4/4"),
        ("beat count", "8"), ("descriptors", "Single,Electric"), ("genre", "Dubstep"), ("key type", "minor"), ("theme", " "),
    ]

    /// Another `uuid` chunk, such as the beats an Apple Loop keeps beside its strings.
    static let otherUUID = CAFChunks.Chunk(id: "uuid", payload: Data(repeating: 0x35, count: 48))

    /// Makes the file an Apple Loop, its chunk behind another `uuid`.
    static func addLoop(_ url: URL, _ strings: [(String, String)] = loop) throws {
        try CAFChunkBuilder.rewrite(url) { chunks in
            let data = try #require(chunks.firstIndex { $0.id == "data" })
            chunks.insert(contentsOf: [otherUUID, CAFChunkBuilder.appleLoop(strings)], at: data)
        }
    }

    /// The row as a reader that did not know CAF stored it.
    static func staleRow(of url: URL) -> MetaAudioFileDescription {
        var row = MetaAudioFileDescription(url: url, fileType: .caf)
        row.artwork.description = url.path
        row.tagReaderVersion = 1
        return row
    }
}
