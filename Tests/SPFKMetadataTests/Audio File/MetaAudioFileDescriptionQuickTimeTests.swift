// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

import AVFoundation
import Foundation
import SPFKMetadataBase
import SPFKTesting
import Testing

@testable import SPFKMetadata

/// QuickTime movies are read through `AVURLAsset`, since `AVAudioFile` can keep one open after closing it.
@Suite(.tags(.file))
struct MetaAudioFileDescriptionQuickTimeTests {
    /// A movie may carry any of the MP4 family's names.
    @Test(arguments: ["mov", "mp4", "m4a", "m4b", "m4v"])
    func parsingLeavesNoFileOpen(pathExtension: String) async throws {
        let url = temporaryURL(pathExtension: pathExtension)
        try FileManager.default.copyItem(at: TestBundleResources.shared.sample_mov, to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let description = try await MetaAudioFileDescription(parsing: url)

        #expect(description.isAVPlayable)
        try await waitUntil("the movie is closed") { OpenFileDescriptors.suffixesHeld(for: url).isEmpty }
    }

    /// A movie with no `ftyp` keeps the type of its wrong name. `AVURLAsset` takes it for that format
    /// and reports a track with a sample rate of its own making.
    @Test(arguments: ["mp3", "aac"])
    func misnamedClassicMovieIsNotPlayable(pathExtension: String) async throws {
        let url = temporaryURL(pathExtension: pathExtension)
        defer { try? FileManager.default.removeItem(at: url) }

        var data = try Data(contentsOf: TestBundleResources.shared.sample_mov)
        try #require(data[4 ..< 8] == Data("ftyp".utf8))
        data.replaceSubrange(4 ..< 8, with: Data("free".utf8))
        try data.write(to: url)

        #expect(try await MetaAudioFileDescription(parsing: url).isAVPlayable == false)
    }

    private func temporaryURL(pathExtension: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("parse-\(UUID().uuidString)")
            .appendingPathExtension(pathExtension)
    }

    /// A row stored before a reparse must not read as changed after it.
    @Test(arguments: [
        TestBundleResources.shared.sample_mov,
        TestBundleResources.shared.sample_dualaudio_mov,
        TestBundleResources.shared.sample_timecode_mov,
        TestBundleResources.shared.qtmeta_mov,
    ])
    func formatMatchesAVAudioFile(url: URL) async throws {
        let expected = try AudioFormatProperties(audioFile: AVAudioFile(forReading: url))
        let format = try #require(try await MetaAudioFileDescription(parsing: url).audioFormat)

        #expect(format.channelCount == expected.channelCount)
        #expect(format.sampleRate == expected.sampleRate)
        #expect(format.bitsPerChannel == expected.bitsPerChannel)
        #expect(abs(format.duration - expected.duration) < 1 / expected.sampleRate)
    }
}
