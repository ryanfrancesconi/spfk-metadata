// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

import Foundation
import SPFKAudioBase
import SPFKBase
import SPFKBaseTesting
import SPFKFileSystem
import SPFKMetadataBase
import SPFKMetadataC
import SPFKTesting
import Testing

@testable import SPFKMetadata

/// A CAF's metadata through every entry point that reads one, and the rows a library stored before
/// any of them did.
@Suite(.tags(.file))
final class CAFReadTests: BinTestCase {
    private static let bext = CAFTestFile.bext

    private func taggedCAF() throws -> URL {
        let url = try copyToBin(url: TestBundleResources.shared.tabla_caf)
        try CAFTestFile.tag(url)
        return url
    }

    private func staleRow(of url: URL) -> MetaAudioFileDescription {
        CAFTestFile.staleRow(of: url)
    }

    private static let tags = TagData(
        tags: [.title: "ID3 title", .artist: "Info artist", .date: "2026-12-29", .rating: "3", .timeSignature: "3/4"],
        customTags: ["CUSTOM": "ID3 custom"]
    )

    private static let fields = RIFFInfoFields(fields: ["Mood": "Dark"], infoTitle: "Info title")

    private func expectMarkers(_ markers: AudioMarkerDescriptionCollection) {
        let markers = markers.markerDescriptions
        #expect(markers.map(\.name) == ["Point", "Range"])
        #expect(markers.map(\.startTime) == [0.25, 0.5])
        #expect(markers.map(\.endTime) == [nil, 1.5])
        #expect(markers.map(\.markerType) == [.cue, .region])
        #expect(markers.first?.hexColor != nil)
    }

    // MARK: - Reads

    @Test func aParseReadsEveryComponent() async throws {
        let description = try await MetaAudioFileDescription(parsing: taggedCAF())

        #expect(description.tagProperties.data == Self.tags)
        #expect(description.riffInfoFields == Self.fields)
        #expect(description.bextDescription == Self.bext)
        #expect(try IXMLMetadata(xml: #require(description.iXMLMetadata)).scene == "Stored scene")
        #expect(description.artwork.cgImage != nil)
        #expect(description.artwork.description != description.url.path)
        #expect(description.readStatus.failed == [])
        #expect(!description.hasStaleTagRead)
        expectMarkers(description.markerCollection)
    }

    @Test func eachComponentReadsAlone() async throws {
        let url = try taggedCAF()

        #expect(try TagProperties(url: url).data == Self.tags)
        #expect(ProductionChunks.readBEXT(from: url, fileType: .caf) == Self.bext)
        #expect(ProductionChunks.readIXML(from: url, fileType: .caf)?.contains("Stored scene") == true)
        #expect(try EmbeddedArtwork.read(from: url) != nil)
        #expect(try ArtworkDescription.read(from: url)?.storedPicture != nil)
        #expect(StoredXMPPacketWrite.storedPacket(in: url) == SafetyNetSetup.packet)
        expectMarkers(try await AudioMarkerDescriptionCollection(url: url))

        let stored = try StoredAudioMetadata(url: url)
        #expect(stored.tags.data == TagData(tags: [.title: "ID3 title", .date: "2026", .rating: "3"], customTags: ["CUSTOM": "ID3 custom"]))
        #expect(stored.info.data == TagData(tags: [.title: "Info title", .artist: "Info artist", .date: "2026-12-29", .timeSignature: "3/4"], customTags: Self.fields.fields))
        #expect(stored.bext == nil)
        #expect(stored.iXML?.contains("Stored scene") == true)
        #expect(stored.xmpPacket == SafetyNetSetup.packet)
    }

    /// What the file no longer holds is dropped, and what a reload does not read is kept.
    @Test func aReloadReplacesTheEmbeddedMetadataAlone() throws {
        let url = try taggedCAF()
        var description = MetaAudioFileDescription(url: url, fileType: .caf)
        description.tagProperties[.album] = "Gone from the file"
        description.bextDescription = BEXTDescription()
        description.markerCollection = AudioMarkerDescriptionCollection(markerDescriptions: [AudioMarkerDescription(name: "Unsaved", startTime: 1)])

        try description.reloadEmbeddedMetadata()

        #expect(description.tagProperties.data == Self.tags)
        #expect(description.bextDescription == Self.bext)
        #expect(description.markerCollection.markerDescriptions.map(\.name) == ["Unsaved"])
    }

    /// Named CAF, holding another container: not an empty file, which a save could then write over.
    @Test func aFileThatIsNotACAFIsAFailedRead() throws {
        let url = bin.appendingPathComponent("not-a-caf.caf")
        try Data("not a caf at all".utf8).write(to: url)

        #expect(throws: MetadataError.readFailed(.tags, url)) { try TagProperties(url: url) }
        #expect(throws: MetadataError.readFailed(.artwork, url)) { try EmbeddedArtwork.read(from: url) }
        #expect(throws: MetadataError.openFailed(url)) { try StoredAudioMetadata(url: url) }
    }

    // MARK: - Apple Loops

    /// The file's own tags win, and the containers compared for alignment stay the file's own.
    @Test func aLoopsStringsShowWhereTheFileHasNoTag() async throws {
        let url = try taggedCAF()
        try CAFTestFile.addLoop(url)

        var expected = Self.tags
        expected.tags[.genre] = "Dubstep"
        expected.tags[.initialKey] = "Ab Minor"
        expected.customTags.merge([
            "CATEGORY": "Bass", "SUBCATEGORY": "Synthetic Bass", "DESCRIPTORS": "Single,Electric", "BEAT COUNT": "8",
        ]) { $1 }

        #expect(expected.tags[.timeSignature] == "3/4")
        #expect(try await MetaAudioFileDescription(parsing: url).tagProperties.data == expected)
        #expect(try TagProperties(url: url).data == expected)

        let stored = try StoredAudioMetadata(url: url)
        #expect(stored.tags.tags[.genre] == nil)
        #expect(stored.info.tags[.genre] == nil)
        #expect(stored.appleLoop.tags[.genre] == "Dubstep")
    }

    /// Version 2 read everything else, so what such a row lacks was removed.
    @Test func aRowReadBeforeLoopsTakesOnlyTheirStrings() throws {
        let url = try taggedCAF()
        try CAFTestFile.addLoop(url)
        var row = MetaAudioFileDescription(url: url, fileType: .caf)
        row.tagProperties.tags = [.title: "Edited title"]
        row.tagReaderVersion = 2
        #expect(row.hasStaleTagRead)

        let refreshed = row.refreshStaleTagRead()
        #expect(refreshed)

        #expect(row.tagProperties.tags == [.title: "Edited title", .genre: "Dubstep", .timeSignature: "4/4", .initialKey: "Ab Minor"])
        #expect(row.bextDescription == nil)
        #expect(row.artwork.cgImage == nil)
        #expect(row.markerCollection.markerDescriptions.isEmpty)
        #expect(!row.hasStaleTagRead)
    }

    // MARK: - Stored rows

    @Test func aStaleRowTakesEverythingTheFileHolds() throws {
        var row = try staleRow(of: taggedCAF())
        #expect(row.hasStaleTagRead)
        #expect(row.staleTagReadRecoversText() == nil)

        let refreshed = row.refreshStaleTagRead()
        #expect(refreshed)

        #expect(row.tagProperties.data == Self.tags)
        #expect(row.riffInfoFields == Self.fields)
        #expect(row.bextDescription == Self.bext)
        #expect(row.iXMLMetadata?.contains("Stored scene") == true)
        #expect(row.artwork.cgImage != nil)
        #expect(row.artwork.description != row.url.path)
        #expect(!row.hasStaleTagRead)
        expectMarkers(row.markerCollection)
    }

    /// The values it lacks were never on screen, so the file's join the edit rather than give way to it.
    @Test func aStaleRowKeepsItsEdits() throws {
        var row = try staleRow(of: taggedCAF())
        row.tagProperties[.title] = "Edited title"
        row.tagProperties.customTags["Custom"] = "Edited custom"
        row.riffInfoFields = RIFFInfoFields(fields: ["mood": "Edited"])
        row.bextDescription = BEXTDescription()
        row.bextDescription?.originator = "Edited originator"
        row.iXMLMetadata = "<BWFXML><TAKE>Edited take</TAKE></BWFXML>"
        // The ID the file's first marker has too.
        row.markerCollection = AudioMarkerDescriptionCollection(markerDescriptions: [AudioMarkerDescription(name: "Edited", startTime: 0.25, markerID: 1)])
        row.artwork = .removed

        let refreshed = row.refreshStaleTagRead()
        #expect(refreshed)

        #expect(row.tagProperties.tags == Self.tags.tags.merging([.title: "Edited title"]) { $1 })
        #expect(row.tagProperties.customTags == ["Custom": "Edited custom"])
        #expect(row.riffInfoFields?.fields == ["Mood": "Dark", "mood": "Edited"])

        var bext = Self.bext
        bext.originator = "Edited originator"
        #expect(row.bextDescription == bext)

        let ixml = try IXMLMetadata(xml: #require(row.iXMLMetadata))
        #expect(ixml.take == "Edited take")
        #expect(ixml.scene == "Stored scene")

        #expect(Set(row.markerCollection.markerDescriptions.compactMap(\.name)) == ["Edited", "Point", "Range"])
        #expect(Set(row.markerCollection.allIDs).count == 3)
        #expect(row.artwork.isRemoval)
        #expect(row.artwork.cgImage == nil)
    }

    /// The refresh runs in the background, so a save can come first: writing the row as it is would
    /// replace the file's metadata with the little the row holds.
    @Test(arguments: [MetadataDirtyFlag.tags, .artwork, .markers])
    func aSaveCompletesAStaleRowFirst(_ flag: MetadataDirtyFlag) async throws {
        let url = try taggedCAF()
        var row = staleRow(of: url)
        row.tagProperties[.title] = "Edited title"

        try row.save(dirtyFlags: [flag])

        let edited = Self.tags.tags.merging([.title: "Edited title"]) { $1 }
        #expect(row.tagProperties.tags == edited)

        let file = try await MetaAudioFileDescription(parsing: url)
        #expect(file.tagProperties.data == TagData(tags: flag == .tags ? edited : Self.tags.tags, customTags: Self.tags.customTags))
        #expect(file.riffInfoFields?.fields == Self.fields.fields)
        #expect(file.bextDescription == Self.bext)
        #expect(file.iXMLMetadata?.contains("Stored scene") == true)

        for description in [row, file] {
            #expect(description.artwork.cgImage != nil)
            expectMarkers(description.markerCollection)
        }
    }

    /// A value removed from a row that did show it is an edit, not a gap.
    @Test func aSaveLeavesACurrentRowAsItIs() async throws {
        let url = try taggedCAF()
        var row = try await MetaAudioFileDescription(parsing: url)
        row.tagProperties.remove(tag: .artist)
        row.artwork.cgImage = nil

        try row.save(dirtyFlags: [.tags, .artwork])

        let file = try await MetaAudioFileDescription(parsing: url)
        for description in [row, file] {
            #expect(description.tagProperties.tags[.artist] == nil)
            #expect(description.artwork.cgImage == nil)
        }
    }

    #if os(macOS)
    /// The Finder tag beside the refused tags is the part that could still have been written.
    @Test func aStaleRowThatCannotBeReadWritesNothing() throws {
        let url = bin.appendingPathComponent("damaged.caf")
        try Data("not a caf at all".utf8).write(to: url)
        let before = try Data(contentsOf: url)

        var row = staleRow(of: url)
        row.tagProperties[.title] = "Edited title"
        row.urlProperties.finderTags = FinderTagGroup(tags: [FinderTagDescription(label: "Unwritten")])

        #expect(throws: MetadataError.readFailed(.tags, url)) {
            try row.save(dirtyFlags: [.tags, .finderTags])
        }

        #expect(try Data(contentsOf: url) == before)
        #expect(FinderTagGroup(url: URL(fileURLWithPath: url.path)).tags.isEmpty)
        #expect(row.hasStaleTagRead)
    }

    /// Nothing it writes depends on what the file holds, so an unreadable file does not stop it.
    @Test func aFinderTagSaveDoesNotReadAStaleRow() throws {
        var row = try staleRow(of: taggedCAF())
        row.urlProperties.finderTags = FinderTagGroup(tags: [FinderTagDescription(label: "Written")])

        try row.save(dirtyFlags: [.finderTags])

        #expect(row.hasStaleTagRead)
    }
    #endif
}
