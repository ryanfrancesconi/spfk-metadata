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
        try Self.expectStillKeyed(destination)
    }

    // MARK: - File

    private static let foreignValue = "case-17"

    private static func expectStillKeyed(_ url: URL) throws {
        let meta = try #require(try MP4Atoms(contentsOf: url).box(["moov", "udta", "meta"]))
        #expect(meta.children.contains { $0.type == "keys" })
        #expect(try Data(contentsOf: url).range(of: Data(foreignValue.utf8)) != nil)
    }

    /// `tabla.m4a` with its iTunes atoms replaced by a keyed title and a private key.
    private static func keyedFile() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MP4Keyed-\(UUID().uuidString).m4a")
        try FileManager.default.copyItem(at: TestBundleResources.shared.tabla_m4a, to: url)

        let fields = [("title", "Keyed title"), ("session_id", foreignValue)]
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
