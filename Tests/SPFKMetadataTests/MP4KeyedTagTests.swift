// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

import Foundation
import SPFKMetadata
import SPFKMetadataBase
import SPFKTesting
import Testing

/// An MP4 whose tags are QuickTime keyed metadata (`mdta`), as ffmpeg writes with
/// `use_metadata_tags`, keeps every edit through the package's own save paths.
@Suite(.tags(.file))
struct MP4KeyedTagTests {
    @Test func tagPropertiesSaveKeepsRatingAndTempo() throws {
        let url = try Self.keyedFile()
        defer { try? FileManager.default.removeItem(at: url) }

        var tags = try TagProperties(url: url)
        #expect(tags[.title] == "Keyed title")
        tags[.title] = "Edited"
        tags[.rating] = "4"
        tags[.bpm] = "120"
        try tags.save(to: url)

        let saved = try TagProperties(url: url)
        #expect(saved[.title] == "Edited")
        #expect(saved[.rating] == "4")
        #expect(saved[.bpm] == "120")
        try Self.expectStillKeyed(url)
    }

    @Test func descriptionSaveKeepsArtworkAndLaterTitleEdits() async throws {
        let url = try Self.keyedFile()
        defer { try? FileManager.default.removeItem(at: url) }

        let picture = try await MetaAudioFileDescription(parsing: TestBundleResources.shared.mp3_id3).artwork
        var description = try await MetaAudioFileDescription(parsing: url)
        description.tagProperties[.rating] = "3"
        description.tagProperties[.bpm] = "98"
        description.artwork = picture
        try description.save(dirtyFlags: [.tags, .artwork])

        var saved = try await MetaAudioFileDescription(parsing: url)
        #expect(saved.artwork.cgImage?.width == picture.cgImage?.width)

        saved.tagProperties[.title] = "Edited"
        try saved.save(dirtyFlags: [.tags])

        let reopened = try await MetaAudioFileDescription(parsing: url)
        #expect(reopened.tagProperties[.title] == "Edited")
        #expect(reopened.tagProperties[.rating] == "3")
        #expect(reopened.tagProperties[.bpm] == "98")
        #expect(try #require(reopened.artwork.cgImage).width == picture.cgImage?.width)
        try Self.expectStillKeyed(url)
    }

    @Test func copiedTagsKeepRatingAndTempo() throws {
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("MP4KeyedSource-\(UUID().uuidString).m4a")
        let destination = try Self.keyedFile()
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination)
        }

        try FileManager.default.copyItem(at: TestBundleResources.shared.tabla_m4a, to: source)
        var tags = try TagProperties(url: source)
        tags[.title] = "Copied"
        tags[.rating] = "5"
        tags[.bpm] = "87"
        try tags.save(to: source)

        try TagProperties.copyTags(from: source, to: destination)

        let copied = try TagProperties(url: destination)
        #expect(copied[.title] == "Copied")
        #expect(copied[.rating] == "5")
        #expect(copied[.bpm] == "87")

        let values = try Self.values(in: destination)
        #expect(values["title"] == "Copied")
        #expect(values["session_id"] == nil)
    }

    /// Stored under the names ffmpeg reads, in the key it already wrote where there is one.
    @Test func replayGainIsStoredUnderPlainNames() throws {
        let url = try Self.keyedFile([("title", "Keyed title"), ("replaygain_track_gain", "-6.00 dB")])
        defer { try? FileManager.default.removeItem(at: url) }

        var tags = try TagProperties(url: url)
        #expect(tags[.replayGainTrackGain] == "-6.00 dB")
        tags[.replayGainTrackGain] = "-12.00 dB"
        tags[.replayGainTrackPeak] = "0.500000"
        try tags.save(to: url)

        #expect(try Self.values(in: url) == [
            "title": "Keyed title",
            "replaygain_track_gain": "-12.00 dB",
            "REPLAYGAIN_TRACK_PEAK": "0.500000",
        ])
    }

    /// ffmpeg's `rating` is the content advisory, whose values would pass for stars.
    @Test func advisoryIsNeitherReadNorWrittenAsStars() throws {
        let url = try Self.keyedFile([("title", "Keyed title"), ("rating", "4")])
        defer { try? FileManager.default.removeItem(at: url) }

        var tags = try TagProperties(url: url)
        #expect(tags[.rating] == nil)
        tags[.rating] = "3"
        try tags.save(to: url)

        #expect(try TagProperties(url: url)[.rating] == "3")
        #expect(try Self.values(in: url) == ["title": "Keyed title", "rating": "4", "rate": "60"])
    }

    // MARK: - File

    private static let foreignValue = "case-17"

    private static func expectStillKeyed(_ url: URL) throws {
        #expect(try values(in: url)["session_id"] == foreignValue)
    }

    /// The text stored under each key that has a value, by the key's own spelling.
    private static func values(in url: URL) throws -> [String: String] {
        let atoms = try MP4Atoms(contentsOf: url)
        let table = Data(try #require(atoms.box(["moov", "udta", "meta", "keys"])).payload.dropFirst(8))
        let keys = try MP4Atoms(table).boxes("mdta").map { String(decoding: $0.payload, as: UTF8.self) }

        return try atoms.items().reduce(into: [:]) { values, item in
            let index = item.key.unicodeScalars.reduce(0) { $0 << 8 | Int($1.value) }
            let key = try #require(keys.indices.contains(index - 1) ? keys[index - 1] : nil)
            values[key] = item.values.first?.text
        }
    }

    /// `tabla.m4a` with its iTunes atoms replaced by keyed `fields`.
    private static func keyedFile(
        _ fields: [(String, String)] = [("title", "Keyed title"), ("session_id", foreignValue)]
    ) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MP4Keyed-\(UUID().uuidString).m4a")
        try FileManager.default.copyItem(at: TestBundleResources.shared.tabla_m4a, to: url)

        let keys = fields.reduce(Data(count: 4) + MP4MoovEditor.be32(UInt32(fields.count))) { table, field in
            table + MP4MoovEditor.Node(type: "mdta", lead: Data(field.0.utf8)).bytes
        }
        let items = fields.indices.map { index in
            MP4MoovEditor.Node(type: "\u{0}\u{0}\u{0}" + String(UnicodeScalar(UInt8(index + 1))),
                               children: [.data(type: 1, value: Data(fields[index].1.utf8))])
        }

        try MP4MoovEditor.rewrite(url) { moov in
            try moov.edit(["udta", "meta"]) { meta in
                meta.children = [
                    MP4MoovEditor.Node(type: "hdlr", lead: Data(count: 8) + Data("mdta".utf8) + Data(count: 13)),
                    MP4MoovEditor.Node(type: "keys", lead: keys),
                    MP4MoovEditor.Node(type: "ilst", children: items),
                    // Takes up what `meta` gave up, so `moov` keeps its size.
                    MP4MoovEditor.Node(type: "free"),
                ]
            }
        }
        return url
    }
}
