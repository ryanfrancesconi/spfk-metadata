// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

import Foundation
import SPFKBase
import SPFKBaseTesting
import SPFKMetadataBase
import SPFKTesting
import Testing

@testable import SPFKMetadata
@testable import SPFKMetadataC

@Suite(.tags(.file))
class XiphChapterUtilTests: BinTestCase {
    func getChapters(in url: URL) -> [ChapterMarker] {
        let chapters = XiphChapterUtil.read(url.path) as? [ChapterMarker] ?? []
        return chapters
    }

    // MARK: - FLAC

    @Test func writeAndReadChaptersFLAC() async throws {
        let tmpfile = try copyToBin(url: TestBundleResources.shared.tabla_flac)

        let markers: [ChapterMarker] = [
            ChapterMarker(name: "Intro", startTime: 0, endTime: 1.5),
            ChapterMarker(name: "Verse", startTime: 1.5, endTime: 3),
            ChapterMarker(name: "Outro", startTime: 3, endTime: 4.5),
        ]

        #expect(XiphChapterUtil.write(markers, to: tmpfile.path))

        let readBack = getChapters(in: tmpfile)

        #expect(readBack.count == 3)
        #expect(readBack.map { $0.name } == ["Intro", "Verse", "Outro"])
        #expect(readBack.map { $0.startTime } == [0, 1.5, 3])
    }

    @Test func removeChaptersFLAC() async throws {
        let tmpfile = try copyToBin(url: TestBundleResources.shared.tabla_flac)

        let markers: [ChapterMarker] = [
            ChapterMarker(name: "Ch1", startTime: 0, endTime: 1),
            ChapterMarker(name: "Ch2", startTime: 1, endTime: 2),
        ]

        #expect(XiphChapterUtil.write(markers, to: tmpfile.path))
        #expect(getChapters(in: tmpfile).count == 2)

        #expect(XiphChapterUtil.remove(tmpfile.path))
        #expect(getChapters(in: tmpfile).count == 0)
    }

    @Test func readChaptersFLAC() async throws {
        let chapters = getChapters(in: TestBundleResources.shared.tabla_flac)
        #expect(chapters.count == 5)
    }

    // MARK: - OGG Vorbis

    @Test func writeAndReadChaptersOGG() async throws {
        let tmpfile = try copyToBin(url: TestBundleResources.shared.tabla_ogg)

        let markers: [ChapterMarker] = [
            ChapterMarker(name: "Part A", startTime: 0.5, endTime: 2),
            ChapterMarker(name: "Part B", startTime: 2, endTime: 3.5),
        ]

        #expect(XiphChapterUtil.write(markers, to: tmpfile.path))

        let readBack = getChapters(in: tmpfile)

        #expect(readBack.count == 2)
        #expect(readBack.map { $0.name } == ["Part A", "Part B"])
        #expect(readBack.map { $0.startTime } == [0.5, 2])
    }

    @Test func removeChaptersOGG() async throws {
        let tmpfile = try copyToBin(url: TestBundleResources.shared.tabla_ogg)

        let markers: [ChapterMarker] = [
            ChapterMarker(name: "Only", startTime: 0, endTime: 1),
        ]

        #expect(XiphChapterUtil.write(markers, to: tmpfile.path))
        #expect(getChapters(in: tmpfile).count == 1)

        #expect(XiphChapterUtil.remove(tmpfile.path))
        #expect(getChapters(in: tmpfile).count == 0)
    }

    // MARK: - Encoding

    @Test(arguments: [TestBundleResources.shared.tabla_flac, TestBundleResources.shared.tabla_ogg])
    func nonASCIIChapterNameRoundTrips(source: URL) async throws {
        let tmpfile = try copyToBin(url: source)
        let name = "Café 日本"

        #expect(XiphChapterUtil.write([ChapterMarker(name: name, startTime: 1, endTime: 2)], to: tmpfile.path))
        #expect(getChapters(in: tmpfile).map(\.name) == [name])

        for _ in 0 ..< 2 {
            var description = try await MetaAudioFileDescription(parsing: tmpfile)
            try description.save(dirtyFlags: [.markers])
        }

        #expect(getChapters(in: tmpfile).map(\.name) == [name])
    }

    // MARK: - Timestamp precision

    @Test func timestampPrecision() async throws {
        let tmpfile = try copyToBin(url: TestBundleResources.shared.tabla_flac)

        let markers: [ChapterMarker] = [
            ChapterMarker(name: "Precise", startTime: 3661.123, endTime: 7322.456),
        ]

        #expect(XiphChapterUtil.write(markers, to: tmpfile.path))

        let readBack = getChapters(in: tmpfile)

        #expect(readBack.count == 1)
        #expect(readBack[0].name == "Precise")
        // Verify HH:MM:SS.mmm round-trip (01:01:01.123 and 02:02:02.456)
        #expect(abs(readBack[0].startTime - 3661.123) < 0.002)
        #expect(abs(readBack[0].endTime - 7322.456) < 0.002)
    }

    // MARK: - Color round-trip

    @Test func colorRoundTripFLAC() async throws {
        let tmpfile = try copyToBin(url: TestBundleResources.shared.tabla_flac)
        let hex = HexColor(string: "FF0000FF")!

        let desc = AudioMarkerDescription(name: "Red Cue", startTime: 1.0, hexColor: hex)
        #expect(XiphChapterUtil.write([desc.colorEncodedChapterMarker], to: tmpfile.path))

        let collection = try await AudioMarkerDescriptionCollection(url: tmpfile)
        #expect(collection.markerDescriptions.count == 1)
        #expect(collection.markerDescriptions[0].name == "Red Cue")
        #expect(collection.markerDescriptions[0].hexColor?.stringValue == "FF0000FF")
    }

    @Test func colorRoundTripOGG() async throws {
        let tmpfile = try copyToBin(url: TestBundleResources.shared.tabla_ogg)
        let hex = HexColor(string: "00FF00FF")!

        let desc = AudioMarkerDescription(name: "Green Cue", startTime: 0.5, hexColor: hex)
        #expect(XiphChapterUtil.write([desc.colorEncodedChapterMarker], to: tmpfile.path))

        let collection = try await AudioMarkerDescriptionCollection(url: tmpfile)
        #expect(collection.markerDescriptions.count == 1)
        #expect(collection.markerDescriptions[0].name == "Green Cue")
        #expect(collection.markerDescriptions[0].hexColor?.stringValue == "00FF00FF")
    }

    @Test func endTimeRoundTrip() async throws {
        let tmpfile = try copyToBin(url: TestBundleResources.shared.tabla_flac)

        let markers: [ChapterMarker] = [
            ChapterMarker(name: "Ch1", startTime: 0.5, endTime: 1.5),
            ChapterMarker(name: "Ch2", startTime: 1.5, endTime: 3.0),
            ChapterMarker(name: "Ch3", startTime: 3.0, endTime: 4.0),
        ]

        #expect(XiphChapterUtil.write(markers, to: tmpfile.path))

        let readBack = getChapters(in: tmpfile)

        #expect(readBack.count == 3)
        #expect(abs(readBack[0].startTime - 0.5) < 0.002)
        #expect(abs(readBack[0].endTime - 1.5) < 0.002)
        #expect(abs(readBack[1].startTime - 1.5) < 0.002)
        #expect(abs(readBack[1].endTime - 3.0) < 0.002)
        #expect(abs(readBack[2].startTime - 3.0) < 0.002)
        // CHAPTER000END is written, so last chapter endTime round-trips correctly
        #expect(abs(readBack[2].endTime - 4.0) < 0.002)
    }

    /// With no END field a chapter reads back as a point, so a save writes it as one again.
    @Test func pointChaptersReadBackAsPoints() async throws {
        let tmpfile = try copyToBin(url: TestBundleResources.shared.tabla_flac)

        let markers: [ChapterMarker] = [
            ChapterMarker(name: "", startTime: 0.5, endTime: 0.5),
            ChapterMarker(name: "Ch2", startTime: 1.5, endTime: 1.5),
        ]

        #expect(XiphChapterUtil.write(markers, to: tmpfile.path))

        let readBack = getChapters(in: tmpfile)

        #expect(readBack.map(\.name) == ["", "Ch2"])
        #expect(readBack.map(\.startTime) == [0.5, 1.5])
        #expect(readBack.map(\.endTime) == [0.5, 1.5])
    }
}
