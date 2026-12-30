// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

import Foundation
import SPFKAudioBase
import SPFKBase
import SPFKBaseTesting
import SPFKMetadataBase
import SPFKMetadataC
import SPFKTesting
import Testing

@testable import SPFKMetadata

/// What each writer puts in a CAF, read back from its chunks.
@Suite(.tags(.file))
final class CAFSaveTests: BinTestCase {
    private func taggedCAF(_ name: String = "tagged.caf") throws -> URL {
        let url = bin.appendingPathComponent(name)
        try FileManager.default.copyItem(at: TestBundleResources.shared.tabla_caf, to: url)
        try CAFTestFile.tag(url)
        return url
    }

    /// The `info` strings, empty values included.
    private func info(_ url: URL) throws -> [String: String] {
        try Dictionary(CAFChunks(contentsOf: url).infoStrings().map { ($0.key, $0.value) }) { first, _ in first }
    }

    private func id3(_ url: URL) throws -> [String: String] {
        let file = CAFFileC(path: url.path)
        try #require(file.loadTags())
        return file.id3Properties as? [String: String] ?? [:]
    }

    /// Parses, edits and saves, returning what failed.
    @discardableResult
    private func save(
        _ url: URL, _ components: Set<MetadataComponent> = [.tags, .rating, .bext, .ixml], _ edit: (inout MetaAudioFileDescription) throws -> Void
    ) async throws -> (failed: Set<MetadataComponent>, notes: Set<MetadataSaveNote>, description: MetaAudioFileDescription) {
        var description = try await MetaAudioFileDescription(parsing: url)
        try edit(&description)
        let result = try description.saveCAF(components, storedXMPPacket: .keep)
        return (result.failed, result.notes, description)
    }

    // MARK: - Tags

    /// Mapped tags go to both places; the fields no tag maps, and the encoder's and private keys, are left alone.
    @Test func editedTagsReachInfoAndID3() async throws {
        let url = try taggedCAF()

        try await save(url) {
            $0.tagProperties[.title] = "New title"
            $0.tagProperties.remove(tag: .artist)
            $0.tagProperties[.genre] = "New genre"
        }

        var expected = CAFTestFile.info
        expected["title"] = "New title"
        expected["artist"] = nil
        expected["genre"] = "New genre"
        #expect(try info(url) == expected)

        #expect(try id3(url) == [
            "TITLE": "New title", "DATE": "2026-12-29", "GENRE": "New genre", "TIMESIGNATURE": "3/4", "RATING": "3", "CUSTOM": "ID3 custom",
        ])

        let reread = try await MetaAudioFileDescription(parsing: url)
        #expect(reread.tagProperties[.artist] == nil)
        #expect(reread.riffInfoFields?.fields == ["Mood": "Dark"])
    }

    /// Left in one key, the old date would come back from the other.
    @Test(arguments: [("2025", ["year": "2025"]), ("2025-03-04", ["year": "2025", "recorded date": "2025-03-04"]), (nil, [:])] as [(String?, [String: String])])
    func anEditedDateReplacesBothKeys(date: String?, keys: [String: String]) async throws {
        let url = try taggedCAF()
        try await save(url) { $0.tagProperties.tags[.date] = date }

        #expect(try info(url).filter { ["year", "recorded date"].contains($0.key) } == keys)
        #expect(try TagProperties(url: url).tags[.date] == date)
    }

    @Test func infoFieldsAreWrittenToInfoAlone() async throws {
        let url = try taggedCAF()
        let before = try id3(url)

        try await save(url) {
            $0.riffInfoFields?.fields = ["mood": "Bright", "Key Feeling": "Added", ".private": "Edited", "source bit depth": "Edited"]
        }

        var expected = CAFTestFile.info
        expected["Mood"] = nil
        expected["mood"] = "Bright"
        expected["Key Feeling"] = "Added"
        #expect(try info(url) == expected)
        #expect(try id3(url) == before)
    }

    /// A description that never read the fields leaves them.
    @Test func unreadInfoFieldsAreKept() async throws {
        let url = try taggedCAF()
        try await save(url) {
            $0.riffInfoFields = nil
            $0.tagProperties[.title] = "New title"
        }
        #expect(try info(url)["Mood"] == "Dark")
    }

    @Test func aRatingEditChangesTheRatingAlone() async throws {
        let url = try taggedCAF()
        try await save(url) { $0.tagProperties[.rating] = "5" }

        #expect(try id3(url) == CAFTestFile.id3.merging(["RATING": "5"]) { $1 })
        #expect(try info(url) == CAFTestFile.info)

        try await save(url) { $0.tagProperties[.rating] = nil }
        #expect(try id3(url)["RATING"] == nil)
    }

    /// A tag asked for in `info` is written there although the tags already hold it.
    @Test func aMirroredTagIsWrittenToInfo() async throws {
        let url = try taggedCAF()
        let result = try await save(url) { $0.riffInfoFields?.tagsToMirror = [.title] }
        #expect(result.failed.isEmpty)
        #expect(try info(url)["title"] == "ID3 title")
    }

    // MARK: - Apple Loops

    /// With no tag of its own.
    private func loopCAF() throws -> URL {
        let url = bin.appendingPathComponent("loop.caf")
        try FileManager.default.copyItem(at: TestBundleResources.shared.tabla_caf, to: url)
        try CAFChunkBuilder.rewrite(url) { $0.removeAll { $0.id == "info" } }
        try CAFTestFile.addLoop(url)
        return url
    }

    private func loopChunks(_ url: URL) throws -> [Data] {
        try CAFChunks(contentsOf: url).payloads("uuid")
    }

    /// Copied into the file's tags, they would hide what Logic later writes to the chunk.
    @Test func anUnrelatedEditLeavesALoopsStringsWhereTheyAre() async throws {
        let url = try loopCAF()
        let chunks = try loopChunks(url)

        let saved = try await save(url) { $0.tagProperties[.title] = "New title" }

        #expect(try id3(url) == ["TITLE": "New title"])
        #expect(try info(url)["genre"] == nil)
        #expect(try loopChunks(url) == chunks)
        #expect(try await MetaAudioFileDescription(parsing: url).tagProperties.data == saved.description.tagProperties.data)
        #expect(saved.description.tagProperties.tags[.genre] == "Dubstep")
    }

    /// What Logic then shows, and the file's own tags for everything else.
    @Test func anEditedLoopStringReachesTheLoopAndTheFilesOwnTags() async throws {
        let url = try loopCAF()

        let saved = try await save(url) {
            $0.tagProperties[.genre] = "House"
            $0.tagProperties.customTags["CATEGORY"] = "Drums"
        }

        #expect(saved.failed.isEmpty)
        #expect(saved.notes.isEmpty)
        #expect(try id3(url) == ["GENRE": "House", "CATEGORY": "Drums"])
        #expect(try info(url)["genre"] == "House")
        #expect(try loopChunks(url).contains(Self.loopChunk(["genre": "House", "category": "Drums"]).payload))
        #expect(try await MetaAudioFileDescription(parsing: url).tagProperties.data == saved.description.tagProperties.data)
    }

    @Test func aRemovedLoopStringIsEmptied() async throws {
        let url = try loopCAF()

        let saved = try await save(url) {
            $0.tagProperties.remove(tag: .genre)
            $0.tagProperties[.title] = "New title"
        }

        #expect(saved.notes.isEmpty)
        #expect(saved.description.tagProperties.tags[.genre] == nil)
        #expect(try TagProperties(url: url)[.genre] == nil)
        #expect(try loopChunks(url).contains(Self.loopChunk(["genre": ""]).payload))
    }

    /// The loop's tempo follows it, so it is the file's own tag alone, and the user is told.
    @Test func anEditedTimeSignatureLeavesTheLoop() async throws {
        let url = try loopCAF()
        let chunks = try loopChunks(url)

        let saved = try await save(url) { $0.tagProperties[.timeSignature] = "3/4" }

        #expect(saved.notes == [.appleLoopNotUpdated])
        #expect(try loopChunks(url) == chunks)
        #expect(try TagProperties(url: url)[.timeSignature] == "3/4")
    }

    /// The strings of `CAFTestFile.loop` with `edits` made.
    private static func loopChunk(_ edits: [String: String] = [:]) -> CAFChunks.Chunk {
        CAFChunkBuilder.appleLoop(CAFTestFile.loop.map { ($0.0, edits[$0.0] ?? $0.1) })
    }

    private static let midi = CAFChunks.Chunk(id: "midi", payload: Data(repeating: 0x4D, count: 200))
    private static let overview = CAFChunks.Chunk(id: "ovvw", payload: Data(repeating: 0x4F, count: 300))

    /// A tagged loop holding MIDI: `beside`, then the loop's strings, then its `midi` and overview.
    private func midiLoopCAF(beside: Set<String>, midi: Bool = true) throws -> URL {
        let url = try taggedCAF("midi.caf")

        try CAFChunkBuilder.rewrite(url) { chunks in
            chunks.removeAll { $0.id == "free" }
            let moved = chunks.filter { beside.contains($0.id) }
            chunks.removeAll { beside.contains($0.id) }
            chunks += [CAFTestFile.otherUUID] + moved + [Self.loopChunk()] + (midi ? [Self.midi] : []) + [Self.overview]
        }

        return url
    }

    /// Every part of a save that also edits a loop string to a longer one.
    private func saveEverything(_ url: URL) async throws -> (failed: Set<MetadataComponent>, notes: Set<MetadataSaveNote>, description: MetaAudioFileDescription) {
        try await save(url, Set(MetadataComponent.allCases)) {
            $0.tagProperties[.genre] = "Drum and Bass"
            $0.tagProperties[.title] = "New title"
            $0.tagProperties[.rating] = "5"
            $0.iXMLMetadata = SafetyNetSetup.iXML
            $0.markerCollection = AudioMarkerDescriptionCollection(markerDescriptions: [AudioMarkerDescription(name: "New", startTime: 0.1)])
        }
    }

    private func expectEverythingSaved(_ url: URL, _ description: MetaAudioFileDescription) async throws {
        let reread = try await MetaAudioFileDescription(parsing: url)
        #expect(reread.tagProperties.data == description.tagProperties.data)
        #expect(reread.tagProperties[.genre] == "Drum and Bass")
        #expect(reread.tagProperties[.rating] == "5")
        #expect(reread.tagProperties[.artist] == "Info artist")
        #expect(reread.riffInfoFields?.fields == ["Mood": "Dark"])
        #expect(reread.iXMLMetadata == description.iXMLMetadata)
        #expect(reread.bextDescription == CAFTestFile.bext)
        #expect(reread.markerCollection.markerDescriptions.map(\.name) == ["New"])
        #expect(reread.artwork.pictureRef != nil)
        #expect(StoredXMPPacketWrite.storedPacket(in: url) == SafetyNetSetup.packet)
    }

    /// Logic Pro imports a MIDI loop whose strings moved as audio, so room is made for them.
    @Test(arguments: [["info"], ["ID3 "], ["iXML"], ["info", "ID3 ", "iXML"]] as [Set<String>])
    func aMIDILoopsStringsGrowIntoTheRoomOfOurChunks(beside: Set<String>) async throws {
        let url = try midiLoopCAF(beside: beside)
        let others = try CAFChunks(contentsOf: url).chunks.filter { ["desc", "data", "uuid", "midi", "ovvw"].contains($0.id) }

        let saved = try await saveEverything(url)
        #expect(saved.failed.isEmpty)
        #expect(saved.notes.isEmpty)

        let chunks = try CAFChunks(contentsOf: url).chunks
        let written = Self.loopChunk(["genre": "Drum and Bass"])
        #expect(chunks.filter { ["desc", "data", "uuid", "midi", "ovvw"].contains($0.id) } == others.map { $0 == Self.loopChunk() ? written : $0 })
        for id in ["info", "ID3 ", "iXML"] { #expect(chunks.count { $0.id == id } == 1) }
        try await expectEverythingSaved(url, saved.description)
    }

    /// Each chunk moved keeps its bytes when nothing else is saved, one of the same content included.
    @Test func roomIsMadeWithoutChangingAChunk() throws {
        let url = try midiLoopCAF(beside: ["info", "ID3 ", "iXML"])
        let ours = { try CAFChunks(contentsOf: url).chunks.filter { ["info", "ID3 ", "iXML"].contains($0.id) }.sorted { $0.id < $1.id } }
        let before = try ours()

        let file = CAFFileC.componentWriter(path: url.path)
        file.loopNeedsSave = true
        file.loopStrings["genre"] = String(repeating: "Longer than any one of the chunks. ", count: 50)
        #expect(file.save())
        #expect(try ours() == before)
    }

    /// A save cut short while making room leaves a chunk and its copy. The next one leaves the new alone,
    /// which grew past the other and would be read after it.
    @Test func aCopyLeftByAnInterruptedSaveIsRemoved() async throws {
        let url = try midiLoopCAF(beside: ["info"])
        try CAFChunkBuilder.rewrite(url) { chunks in
            chunks.append(try #require(chunks.first { $0.id == "info" }))
        }

        let comment = String(repeating: "Longer than before. ", count: 20)
        try await save(url) { $0.tagProperties[.comment] = comment }

        #expect(try CAFChunks(contentsOf: url).payloads("info").count == 1)
        #expect(try info(url)["comments"] == comment)
        #expect(try info(url)["artist"] == "Info artist")
    }

    /// The loop's strings stay as they were, and everything else the save was asked for is written.
    @Test func aLoopEditWithNoRoomIsSavedAsTheFilesOwnTag() async throws {
        let url = try midiLoopCAF(beside: [])
        let foreign = { try CAFChunks(contentsOf: url).chunks.filter { ["desc", "data", "uuid", "midi", "ovvw"].contains($0.id) } }
        let before = try foreign()

        let saved = try await saveEverything(url)
        #expect(saved.failed.isEmpty)
        #expect(saved.notes == [.appleLoopNotUpdated])
        #expect(try foreign() == before)
        try await expectEverythingSaved(url, saved.description)

        // Said once, not by each later save.
        let later = try await save(url) { $0.tagProperties[.title] = "Another title" }
        #expect(later.notes.isEmpty)
        #expect(try TagProperties(url: url)[.genre] == "Drum and Bass")
    }

    /// Without MIDI the strings may move, and nothing else does.
    @Test func anAudioLoopsStringsMoveWhereTheyFit() async throws {
        let url = try midiLoopCAF(beside: [], midi: false)
        let foreign = { try CAFChunks(contentsOf: url).chunks.filter { ["desc", "data", "ovvw"].contains($0.id) || $0 == CAFTestFile.otherUUID } }
        let before = try foreign()

        let saved = try await saveEverything(url)
        #expect(saved.failed.isEmpty)
        #expect(saved.notes.isEmpty)
        #expect(try foreign() == before)
        #expect(try loopChunks(url).contains(Self.loopChunk(["genre": "Drum and Bass"]).payload))
        try await expectEverythingSaved(url, saved.description)
    }

    /// A copy has no loop chunk of its own to show them from.
    @Test func aCopyCarriesALoopsStringsAsTags() throws {
        let source = try loopCAF()
        let wav = try copyToBin(url: TestBundleResources.shared.tabla_wav)
        let caf = bin.appendingPathComponent("copy.caf")
        try FileManager.default.copyItem(at: TestBundleResources.shared.tabla_caf, to: caf)

        for destination in [wav, caf] {
            try TagProperties.copyTags(from: source, to: destination)
            let tags = try TagProperties(url: destination)
            #expect(tags[.timeSignature] == "4/4")
            #expect(tags[.initialKey] == "Ab Minor")
            #expect(tags.customTags["CATEGORY"] == "Bass")
        }
    }

    // MARK: - BEXT and iXML

    @Test func bothEditsLandInOneDocument() async throws {
        let url = try taggedCAF()

        let saved = try await save(url) {
            $0.bextDescription?.originator = "New originator"
            var ixml = try IXMLMetadata(xml: #require($0.iXMLMetadata))
            ixml.scene = "New scene"
            $0.iXMLMetadata = ixml.xml
        }

        #expect(saved.failed.isEmpty)

        let reread = try await MetaAudioFileDescription(parsing: url)
        var bext = CAFTestFile.bext
        bext.originator = "New originator"
        #expect(reread.bextDescription == bext)
        #expect(try IXMLMetadata(xml: #require(reread.iXMLMetadata)).scene == "New scene")

        // The row is not parsed again after a save.
        #expect(saved.description.bextDescription == reread.bextDescription)
        #expect(saved.description.iXMLMetadata == reread.iXMLMetadata)
    }

    @Test func clearingOneLeavesTheOther() async throws {
        let withoutBEXT = try taggedCAF("bext.caf")
        try await save(withoutBEXT) { $0.bextDescription = nil }
        #expect(ProductionChunks.readBEXT(from: withoutBEXT, fileType: .caf) == nil)
        #expect(ProductionChunks.readIXML(from: withoutBEXT, fileType: .caf)?.contains("Stored scene") == true)

        let withoutIXML = try taggedCAF("ixml.caf")
        try await save(withoutIXML) { $0.iXMLMetadata = nil }
        #expect(ProductionChunks.readBEXT(from: withoutIXML, fileType: .caf) == CAFTestFile.bext)
        #expect(ProductionChunks.readIXML(from: withoutIXML, fileType: .caf)?.contains("Stored scene") == false)

        let withoutEither = try taggedCAF("both.caf")
        try await save(withoutEither) {
            $0.bextDescription = nil
            $0.iXMLMetadata = nil
        }
        #expect(try CAFChunks(contentsOf: withoutEither).payloads("iXML").isEmpty)
    }

    /// Writing text that has no place for the BEXT would erase it.
    @Test func iXMLThatDoesNotParseIsNotWrittenOverTheBEXT() async throws {
        let url = try taggedCAF()
        let before = ProductionChunks.readIXML(from: url, fileType: .caf)

        let saved = try await save(url) {
            $0.iXMLMetadata = "not xml"
            $0.tagProperties[.title] = "New title"
        }

        #expect(saved.failed == [.bext, .ixml])
        #expect(saved.description.iXMLMetadata == "not xml")
        #expect(ProductionChunks.readIXML(from: url, fileType: .caf) == before)
        #expect(try TagProperties(url: url)[.title] == "New title")
    }

    @Test func productionChunksWriteOneOrBoth() throws {
        let url = try taggedCAF()
        var bext = CAFTestFile.bext
        bext.originator = "New originator"

        try ProductionChunks.writeBEXT(bext, to: url, fileType: .caf)
        #expect(ProductionChunks.readBEXT(from: url, fileType: .caf) == bext)
        #expect(ProductionChunks.readIXML(from: url, fileType: .caf)?.contains("Stored scene") == true)

        try ProductionChunks.writeIXML(SafetyNetSetup.iXML, to: url, fileType: .caf)
        #expect(ProductionChunks.readIXML(from: url, fileType: .caf) == SafetyNetSetup.iXML)

        try ProductionChunks.removeAll(from: url, fileType: .caf)
        #expect(ProductionChunks.readIXML(from: url, fileType: .caf) == nil)
        #expect(try TagProperties(url: url)[.title] == "ID3 title")
    }

    // MARK: - Markers

    /// The range is a region other apps read, not a suffix on a marker's name.
    @Test func markersWithADurationAreRegions() async throws {
        let url = try taggedCAF()

        try await save(url, [.markers]) {
            $0.markerCollection = AudioMarkerDescriptionCollection(markerDescriptions: [
                AudioMarkerDescription(name: "One", startTime: 0.1),
                AudioMarkerDescription(name: "Two", startTime: 0.2, endTime: 0.6, hexColor: HexColor(string: "00FF00FF")),
            ])
        }

        let chunks = try CAFChunks(contentsOf: url)
        #expect(try chunks.markerLists().joined().map(\.name) == ["One"])
        #expect(try chunks.regions().count == 1)

        let reread = try await AudioMarkerDescriptionCollection(url: url).markerDescriptions
        #expect(reread.map(\.name) == ["One", "Two"])
        #expect(reread.map { $0.endTime.map { ($0 * 10).rounded() } } == [nil, 6])
        #expect(reread.last?.hexColor == HexColor(string: "00FF00FF"))
    }

    // MARK: - Copy and removal

    @Test func tagsCopyIntoAndOutOfACAF() throws {
        let resources = TestBundleResources.shared
        let caf = try taggedCAF()

        // Between two, with the fields no other format has a place for.
        let other = bin.appendingPathComponent("other.caf")
        try FileManager.default.copyItem(at: resources.tabla_caf, to: other)
        try TagProperties.copyTags(from: caf, to: other)
        #expect(try TagProperties(url: other).data == TagProperties(url: caf).data)
        #expect(try info(other)["Mood"] == "Dark")

        let mp3 = try copyToBin(url: resources.tabla_mp3)
        try TagProperties.copyTags(from: caf, to: mp3)
        #expect(try TagProperties(url: mp3).data == TagProperties(url: caf).data)

        // The source's tags alone, the destination's artist gone from `info` too.
        let source = try copyToBin(url: resources.mp3_id3)
        try TagProperties.copyTags(from: source, to: caf)
        #expect(try TagProperties(url: caf).tags == TagProperties(url: source).tags)
        #expect(try info(caf)["Mood"] == "Dark")
    }

    @Test func aSourceWithoutTagsLeavesTheDestination() throws {
        let url = try taggedCAF()
        let before = try Data(contentsOf: url)
        let source = try copyToBin(url: TestBundleResources.shared.tabla_mp3)
        try TagProperties.removeAllTags(in: source)

        try TagProperties.copyTags(from: source, to: url)
        #expect(try Data(contentsOf: url) == before)
    }

    /// The source encoder's padding would cut the copy's audio.
    @Test func gaplessInfoIsNotCopied() throws {
        let source = try copyToBin(url: TestBundleResources.shared.tabla_mp3)
        var tags = try TagProperties(url: source)
        tags[.title] = "Gapless"
        tags.customTags["ITUNSMPB"] = "00000000 00000840"
        try tags.save(to: source)

        let url = try taggedCAF()
        try TagProperties.copyTags(from: source, to: url)
        #expect(try TagProperties(url: url).tags[.title] == "Gapless")
        #expect(try id3(url)["ITUNSMPB"] == nil)
    }

    @Test func removingEveryTagKeepsTheRest() async throws {
        let url = try taggedCAF()
        try TagProperties.removeAllTags(in: url)

        #expect(try info(url) == ["source bit depth": "I24", ".private": "Hidden"])

        let reread = try await MetaAudioFileDescription(parsing: url)
        #expect(reread.tagProperties.data == TagData())
        #expect(reread.artwork.cgImage == nil)
        #expect(StoredXMPPacketWrite.storedPacket(in: url) == nil)
        #expect(reread.bextDescription == CAFTestFile.bext)
        #expect(reread.markerCollection.count == 2)
    }

    // MARK: - Refusals

    /// Every writer says why, and none of them touches the file.
    @Test(arguments: [
        (CAFFileTests.UnsafeFile.unfinished, MetadataError.UnwritableReason.unfinishedRecording),
        (.truncated, .malformedChunks),
    ])
    func anUnsafeFileIsRefusedByEveryWriter(unsafe: CAFFileTests.UnsafeFile, reason: MetadataError.UnwritableReason) async throws {
        let url = try taggedCAF()
        try unsafe.write(to: url)
        let before = try Data(contentsOf: url)
        let expected = MetadataError.unwritable(reason, url)

        var tags = try TagProperties(url: url)
        tags[.title] = "New title"
        let artwork = try #require(EmbeddedArtwork(contentsOf: TestBundleResources.shared.songbird))

        #expect(throws: expected) { try tags.save(to: url) }
        #expect(throws: expected) { try TagProperties.removeAllTags(in: url) }
        #expect(throws: expected) { try TagProperties.copyTags(from: TestBundleResources.shared.mp3_id3, to: url) }
        #expect(throws: expected) { try artwork.write(to: url) }
        #expect(throws: expected) { try EmbeddedArtwork.remove(from: url) }
        #expect(throws: expected) { try ProductionChunks.writeBEXT(BEXTDescription(), to: url, fileType: .caf) }
        #expect(throws: expected) { try StoredXMPPacketWrite.remove.write(to: url) }
        #expect(throws: expected) {
            try EmbeddedAudioMarkers.write([AudioMarkerDescription(name: "New", startTime: 0.1)], to: url, fileType: .caf)
        }

        await #expect(throws: expected) {
            try await self.save(url) { $0.tagProperties[.title] = "New title" }
        }

        #expect(try Data(contentsOf: url) == before)
    }
}
