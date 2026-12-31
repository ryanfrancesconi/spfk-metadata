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
    @Test func parsingLeavesNoFileOpen() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("parse-\(UUID().uuidString)")
            .appendingPathExtension("mov")
        try FileManager.default.copyItem(at: TestBundleResources.shared.sample_mov, to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let description = try await MetaAudioFileDescription(parsing: url)

        #expect(description.isAVPlayable)
        try await waitUntil("the movie is closed") { OpenFileDescriptors.suffixesHeld(for: url).isEmpty }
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
