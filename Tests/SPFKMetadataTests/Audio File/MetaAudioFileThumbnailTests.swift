// Copyright Ryan Francesconi. All Rights Reserved.

import Foundation
import SPFKBase
import SPFKBaseTesting
import SPFKTesting
import Testing

@testable import SPFKMetadata

@Suite(.tags(.file))
final class MetaAudioFileThumbnailTests: TestCaseModel {
    /// A parse must not substitute the file's Finder icon for absent artwork. Doing so stores a
    /// per-machine, per-installed-app image as if it came from the file, and leaves a table row's
    /// icon changing whenever a reparse happens to touch it. Display resolves the file-type icon
    /// instead -- see `NSWorkspace.FinderIcon.fileType(for:)`.
    @Test func fileWithoutEmbeddedArtworkGetsNoImage() async throws {
        let url = TestBundleResources.shared.mp3_no_metadata
        let description = try await MetaAudioFileDescription(parsing: url)

        #expect(description.artwork.cgImage == nil)
        #expect(description.artwork.thumbnailImage == nil)
        #expect(description.artwork.thumbnailData == nil)
    }

    /// The thumbnail's decode costs as much as the whole parse of a file with a large cover, so
    /// the parse leaves it to whoever displays the artwork.
    @Test func aParseLeavesTheThumbnailUnmade() async throws {
        let description = try await MetaAudioFileDescription(parsing: TestBundleResources.shared.mp3_id3)

        #expect(description.artwork.cgImage != nil)
        #expect(description.artwork.thumbnailImage == nil)
        #expect(description.artwork.thumbnailData == nil)
    }

    @Test func aThumbnailIsMadeOnDemand() async throws {
        var description = try await MetaAudioFileDescription(parsing: TestBundleResources.shared.mp3_id3)
        await description.artwork.createThumbnail()

        let thumbnail = try #require(description.artwork.thumbnailImage)
        #expect(thumbnail.width <= 64)
        #expect(thumbnail.height <= 64)
    }
}
