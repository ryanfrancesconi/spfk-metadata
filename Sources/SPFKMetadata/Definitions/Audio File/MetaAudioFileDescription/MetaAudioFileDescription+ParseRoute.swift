// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

import AVFoundation
import Foundation
import SPFKAudioBase
import SPFKMetadataBase
import SPFKVideo

extension MetaAudioFileDescription {
    /// Which stack `init(parsing:)` reads a file through, and so where its format and length come from.
    enum ParseRoute {
        /// Everything through TagLib, the length included where the chunks give it.
        case wave

        case audioFile(AVAudioFile)

        /// `AVAudioFile` refused a container TagLib claims (Matroska). The format comes from TagLib;
        /// without it, `error` stands.
        case tagStore(error: any Error)

        /// Read through `AVAsset`: MXF, which `AVAudioFile` refuses, and QuickTime, which it can
        /// keep open after closing.
        case asset(AudioTrackFormat)

        /// Gated on the format's own `supportsMetadata`, not a list of containers.
        init(url: URL, fileType: AudioFileType?) async throws {
            if fileType == .wav {
                self = .wave
                return
            }

            if fileType?.mayHoldQuickTimeMovie != false, let format = await AudioTrackReader.quickTimeFormat(of: url) {
                self = .asset(format)
                return
            }

            do {
                self = try .audioFile(AVAudioFile(forReading: url))
            } catch {
                if fileType?.supportsMetadata == true {
                    self = .tagStore(error: error)
                } else if let format = await AudioTrackReader.format(of: url) {
                    self = .asset(format)
                } else {
                    throw error
                }
            }
        }

        /// `nil` where the format is read later, from TagLib.
        var audioFormat: AudioFormatProperties? {
            switch self {
            case .wave, .tagStore:
                nil
            case let .audioFile(audioFile):
                AudioFormatProperties(audioFile: audioFile)
            case let .asset(format):
                AudioFormatProperties(
                    channelCount: format.channelCount,
                    sampleRate: format.sampleRate,
                    bitsPerChannel: format.bitsPerChannel,
                    duration: format.duration
                )
            }
        }

        /// Frames AVFoundation can play; 0 when it cannot. Nil for a WAV, which its parse measures.
        var frameCount: AVAudioFramePosition? {
            switch self {
            case .wave: nil
            case let .audioFile(audioFile): audioFile.length
            case .tagStore: 0
            case let .asset(format): format.frameCount
            }
        }
    }
}

extension AudioFileType {
    /// Whether a file typed by `AudioFileType(url:)` can be a QuickTime movie Core Audio opens: one may
    /// carry any MP4 name, and Core Audio refuses it under any other.
    fileprivate var mayHoldQuickTimeMovie: Bool {
        switch self {
        case .mov, .mp4, .m4a, .m4b, .m4v: true
        default: false
        }
    }
}
