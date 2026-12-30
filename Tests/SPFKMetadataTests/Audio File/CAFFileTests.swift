// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

import AVFoundation
import Foundation
import SPFKBase
import SPFKBaseTesting
import SPFKMetadataBase
import SPFKMetadataC
import SPFKTesting
import Testing

@testable import SPFKMetadata

/// `CAFFileC` where ``SafetyNetCAFTests`` does not reach: files it must refuse, chunks that outgrow
/// their space, and marker lists shared with another app.
@Suite(.tags(.file))
final class CAFFileTests: BinTestCase {
    typealias Builder = CAFChunkBuilder

    private func copy(_ edit: (inout [CAFChunks.Chunk]) throws -> Void = { _ in }) throws -> URL {
        let url = try copyToBin(url: TestBundleResources.shared.tabla_caf)
        try Builder.rewrite(url, edit)
        return url
    }

    private func load(_ url: URL) throws -> CAFFileC {
        let file = CAFFileC(path: url.path)
        try #require(file.load())
        return file
    }

    private func marker(_ name: String, _ time: TimeInterval, id: Int32 = -1) -> AudioMarker {
        AudioMarker(name: name, time: time, sampleRate: 0, markerID: id)
    }

    // MARK: - Refusals

    enum UnsafeFile: CaseIterable {
        case unfinished, truncated, padded

        /// As ``CAFChunkBuilder/encode(_:)`` would write it but for the one fault.
        func write(to url: URL) throws {
            let chunks = try CAFChunks(contentsOf: url).chunks
            let data = try #require(chunks.first { $0.id == "data" })
            let others = chunks.filter { $0.id != "data" }

            switch self {
            case .unfinished:
                var file = Builder.encode(others + [data])
                let size = file.count - data.payload.count - 8
                file.replaceSubrange(size ..< size + 8, with: Builder.be(Int64(-1)))
                try file.write(to: url)

            case .truncated:
                try Builder.encode(others + [data]).dropLast(1000).write(to: url)

            case .padded:
                // As Amadeus Pro writes it: a byte after an odd chunk, which CAF does not have.
                let odd = CAFChunks.Chunk(id: "uuid", payload: Data(repeating: 1, count: 33))
                let tag = CAFChunks.Chunk(id: "ID3 ", payload: Data("ID3".utf8) + Data(repeating: 0, count: 60))
                try (Builder.encode(others + [data, odd]) + [0] + Builder.encode([tag]).dropFirst(8)).write(to: url)
            }
        }

        var refusal: CAFFileRefusal {
            self == .unfinished ? .unfinishedRecording : .malformedChunks
        }
    }

    /// Core Audio reports success writing to each of these while losing the chunk or adding it to
    /// the audio.
    @Test(arguments: UnsafeFile.allCases)
    func anUnsafeFileIsRefusedUntouched(_ unsafe: UnsafeFile) throws {
        let url = try copyToBin(url: TestBundleResources.shared.tabla_caf)
        try unsafe.write(to: url)
        let before = try Data(contentsOf: url)

        let file = try load(url)
        file.infoDictionary["title"] = String(repeating: "Too long for the free space. ", count: 400)
        file.id3Properties["TITLE"] = "Title"
        file.iXML = "<BWFXML/>"
        file.markers = [marker("One", 0.1)]

        #expect(!file.save())
        #expect(file.failedComponents == .container)
        #expect(file.refusal == unsafe.refusal)
        #expect(try Data(contentsOf: url) == before)
    }

    @Test func aReadOnlyFileIsRefused() throws {
        let url = try copy()
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: url.path)

        let file = try load(url)
        file.iXML = "<BWFXML/>"

        #expect(!file.save())
        #expect(file.failedComponents == .container)
        #expect(file.refusal == .notOpened)
    }

    @Test func aFileOfAnotherTypeDoesNotLoad() {
        #expect(!CAFFileC(path: TestBundleResources.shared.tabla_wav.path).load())
    }

    // MARK: - Components

    @Test func everyComponentReadsBack() throws {
        let url = try copy()
        let file = try load(url)
        file.infoDictionary["title"] = "テスト曲 Ölé 🎵"
        file.id3Properties["TITLE"] = "テスト曲 Ölé 🎵"
        file.id3Properties["RATING"] = "3"
        file.tagPicture = try TagPicture(picture: SafetyNetSetup.picture(TestBundleResources.shared.sharksandwich))
        file.iXML = "<BWFXML><NOTE>é</NOTE></BWFXML>"
        file.xmpPacket = SafetyNetSetup.packet
        file.xmpNeedsSave = true
        file.markers = [marker("Öne", 0.25), marker("Two", 1)]
        file.regions = [ChapterMarker(name: "Range", startTime: 0.5, endTime: 1.5)]
        #expect(file.save())

        let reread = try load(url)
        #expect(reread.infoDictionary as? [String: String] == ["title": "テスト曲 Ölé 🎵", "artist": "Soundiro", "comments": "Soundiro"])
        #expect(reread.id3Properties as? [String: String] == ["TITLE": "テスト曲 Ölé 🎵", "RATING": "3"])
        #expect(reread.tagPicture?.pictureRef?.cgImage != nil)
        #expect(reread.iXML == "<BWFXML><NOTE>é</NOTE></BWFXML>")
        #expect(reread.xmpPacket == SafetyNetSetup.packet)

        let markers = try #require(reread.markers as? [AudioMarker])
        #expect(markers.map(\.name) == ["Öne", "Two"])
        #expect(markers.map(\.time) == [0.25, 1])

        let regions = try #require(reread.regions as? [ChapterMarker])
        #expect(regions.map(\.name) == ["Range"])
        #expect(regions.map(\.startTime) == [0.5])
        #expect(regions.map(\.endTime) == [1.5])
    }

    /// An empty component leaves no empty chunk behind, which would read as one that is there.
    @Test func emptyComponentsRemoveTheirChunks() throws {
        let url = try copy()
        let file = try load(url)
        file.id3Properties["TITLE"] = "Title"
        file.tagPicture = try TagPicture(picture: SafetyNetSetup.picture(TestBundleResources.shared.sharksandwich))
        file.iXML = "<BWFXML/>"
        file.markers = [marker("One", 0.1)]
        file.regions = [ChapterMarker(name: "Range", startTime: 0.5, endTime: 1.5)]
        try #require(file.save())

        let edited = try load(url)
        for key in edited.infoDictionary.allKeys { edited.infoDictionary[key] = "" }
        edited.id3Properties.removeAllObjects()
        edited.tagPicture = nil
        edited.iXML = nil
        edited.markers = nil
        edited.regions = nil
        #expect(edited.save())

        #expect(try Set(CAFChunks(contentsOf: url).chunks.map(\.id)) == ["desc", "free", "data"])
    }

    /// How an edited Apple Loops chunk compares with the space it has: its own, and `free` beside it.
    enum LoopSpace: CaseIterable {
        case sameSize, smaller, intoFreeAhead, intoFreeBehind, exactlyFillsFree
        case larger, tooLittleSmaller, freeTooSmall, closerFitElsewhere

        var isWritten: Bool {
            switch self {
            case .sameSize, .smaller, .intoFreeAhead, .intoFreeBehind, .exactlyFillsFree: true
            case .larger, .tooLittleSmaller, .freeTooSmall, .closerFitElsewhere: false
            }
        }

        /// The change in size, and the free bytes ahead of and behind the chunk.
        var layout: (growth: Int, ahead: Int?, behind: Int?) {
            switch self {
            case .sameSize: (0, nil, nil)
            case .smaller: (-13, nil, nil)
            case .intoFreeAhead: (20, 21, nil)
            case .intoFreeBehind: (20, nil, 21)
            case .exactlyFillsFree: (20, nil, 8)
            case .larger: (20, nil, nil)
            case .tooLittleSmaller: (-12, nil, nil)
            case .freeTooSmall: (20, nil, 20)
            case .closerFitElsewhere: (20, nil, 6000)
            }
        }
    }

    /// Core Audio writes a chunk of another size into the free space it fits closest, and this file has
    /// some ahead of the loop and behind it. Logic Pro imports a MIDI loop whose strings moved as audio.
    @Test(arguments: LoopSpace.allCases)
    func editedLoopStringsKeepTheirPlaceOrStayAsTheyWere(_ space: LoopSpace) throws {
        func free(_ size: Int?) -> [CAFChunks.Chunk] { size.map { [CAFChunks.Chunk(id: "free", payload: Data(count: $0))] } ?? [] }

        let genre = "Dubstep, twenty-seven bytes"
        let strings = CAFTestFile.loop.map { ($0.0, $0.0 == "genre" ? genre : $0.1) }
        let midi = CAFChunks.Chunk(id: "midi", payload: Data(repeating: 0x4D, count: 200))
        let (growth, ahead, behind) = space.layout

        let url = try copy { chunks in
            let data = try #require(chunks.firstIndex { $0.id == "data" })
            let loop = [CAFTestFile.otherUUID] + free(ahead) + [Builder.appleLoop(strings)] + free(behind) + [midi]
            chunks.insert(contentsOf: loop + free(4000), at: data)
            chunks += [CAFChunks.Chunk(id: "ovvw", payload: Data(repeating: 0x4F, count: 300))] + free(4000)
        }
        let before = try CAFChunks(contentsOf: url).chunks

        let stored = try load(url)
        var tags = TagProperties()
        tags.load(cafFile: stored)
        let edited = String(genre.prefix(genre.count + min(growth, 0) - 1)) + String(repeating: "x", count: max(growth, 0) + 1)
        tags[.genre] = edited
        tags[.title] = "Not a loop string"

        let file = CAFFileC.componentWriter(path: url.path)
        file.setLoopChanges(tags, storedIn: stored)
        // A key the chunk lacks is not added.
        file.loopStrings["collection"] = "Added"
        // Written in the same save, wherever it fits.
        file.iXMLNeedsSave = true
        file.iXML = "<BWFXML/>"
        #expect(file.save() == space.isWritten)
        #expect(file.failedComponents == (space.isWritten ? [] : .loop))

        let written = Builder.appleLoop(strings.map { ($0.0, $0.0 == "genre" ? edited : $0.1) })
        let expected = before.filter { $0.id != "free" }.map { space.isWritten && $0 == Builder.appleLoop(strings) ? written : $0 }
        let after = try CAFChunks(contentsOf: url)
        #expect(after.chunks.filter { !["free", "iXML"].contains($0.id) } == expected)
        #expect(after.first("iXML") != nil)
    }

    @Test func infoLargerThanTheFreeSpaceKeepsTheAudio() throws {
        let url = try copy()
        let audio = try CAFChunks(contentsOf: url).first("data")
        let comment = String(repeating: "Longer than the free space. ", count: 1000)

        let file = try load(url)
        file.infoDictionary["comments"] = comment
        #expect(file.save())

        #expect(try CAFChunks(contentsOf: url).first("data") == audio)
        #expect(try load(url).infoDictionary["comments"] as? String == comment)
        #expect(try AVAudioFile(forReading: url).length == AVAudioFile(forReading: TestBundleResources.shared.tabla_caf).length)
    }

    // MARK: - Markers

    /// Logic Pro's two marker chunks, whose names share `strg` with a region. Core Audio's marker
    /// list reaches the first chunk alone, and growing that one moves it behind the other, so a save
    /// through it loses sight of the markers the last one wrote.
    @Test func repeatedMarkerSavesKeepAnotherAppsMarkersAndNames() throws {
        let url = try copy { chunks in
            chunks.insert(contentsOf: [
                Builder.markers([Builder.marker(type: "tmpo", frame: 0, id: 1), Builder.marker(type: "tmpo", frame: 9000, id: 2)]),
                Builder.markers([Builder.marker(type: "rsyc", frame: 0, id: 0)], timeType: 2),
                Builder.regions([
                    Builder.region(id: 3, flags: 1, markers: [Builder.marker(type: "rbeg", frame: 0, id: 3), Builder.marker(type: "rend", frame: 9000, id: 3)]),
                ]),
                Builder.names([(1, "110.0"), (2, "120.0"), (3, "Loop")]),
            ], at: 1)
        }

        for count in 1 ... 4 {
            let file = try load(url)
            // IDs that clash with the tempo markers', the sync point's and the region's.
            file.markers = (0 ..< count).map { marker("Marker \(count).\($0)", Double($0) / 10, id: Int32($0)) }
            #expect(file.save())

            #expect(try load(url).markers?.compactMap { ($0 as? AudioMarker)?.name } == (0 ..< count).map { "Marker \(count).\($0)" })

            let caf = try CAFChunks(contentsOf: url)
            let typed = try caf.markerLists().map { $0.filter { !$0.type.isEmpty }.map { "\($0.type) \($0.name ?? "unnamed")" } }.filter { !$0.isEmpty }
            #expect(typed == [["tmpo 110.0", "tmpo 120.0"], ["rsyc unnamed"]])
            #expect(try caf.regions().map(\.name) == ["Loop"])
            #expect(try caf.regions().map(\.flags) == [1])
            // No name is left behind for a marker that is gone.
            #expect(try caf.names().count == 3 + count)
        }
    }

    /// A list holding both kinds is one another app keeps too: its typed markers stay in it.
    @Test func aSharedListKeepsItsTypedMarkers() throws {
        let url = try copy { chunks in
            chunks.insert(contentsOf: [
                Builder.markers([Builder.marker(type: "", frame: 100, id: 5), Builder.marker(type: "tmpo", frame: 0, id: 6)]),
                Builder.names([(5, "Ours"), (6, "110.0")]),
            ], at: 1)
        }

        let file = try load(url)
        #expect(file.markers?.count == 1)
        file.markers = nil
        #expect(file.save())

        let caf = try CAFChunks(contentsOf: url)
        #expect(try caf.markerLists().map { $0.map(\.type) } == [["tmpo"]])
        #expect(try caf.names() == [6: "110.0"])
    }

    /// Renaming one region keeps the flags and IDs of both, and the loop's own record.
    @Test func aRenamedRegionKeepsItsRecord() throws {
        let start = Builder.region(id: 3, flags: 2, markers: [Builder.marker(type: "rbeg", frame: 0, id: 3), Builder.marker(type: "rend", frame: 4800, id: 3)])
        let loop = Builder.region(id: 4, flags: 3, markers: [Builder.marker(type: "slbg", frame: 10, id: 7), Builder.marker(type: "slen", frame: 20, id: 8)])
        let url = try copy { $0.insert(contentsOf: [Builder.regions([start, loop]), Builder.names([(3, "Start"), (4, "Loop")])], at: 1) }

        let file = try load(url)
        let region = try #require(file.regions?.first as? ChapterMarker)
        #expect(file.regions?.count == 1)
        region.name = "Renamed"
        #expect(file.save())

        let regions = try CAFChunks(contentsOf: url).regions().sorted { $0.id < $1.id }
        #expect(regions.map(\.id) == [3, 4])
        #expect(regions.map(\.flags) == [2, 3])
        #expect(regions.map(\.name) == ["Renamed", "Loop"])
    }

    /// Malformed names cannot be rewritten without losing some, so only the markers fail.
    @Test func unreadableNamesFailTheMarkersAlone() throws {
        let names = CAFChunks.Chunk(id: "strg", payload: Builder.be(UInt32(9)) + Data([1, 2, 3]))
        let url = try copy { $0.insert(names, at: 1) }

        let file = try load(url)
        file.markers = [marker("One", 0.1)]
        file.iXML = "<BWFXML/>"
        #expect(!file.save())
        #expect(file.failedComponents == .markers)

        #expect(try CAFChunks(contentsOf: url).first("strg") == names)
        #expect(try load(url).iXML == "<BWFXML/>")
    }
}
