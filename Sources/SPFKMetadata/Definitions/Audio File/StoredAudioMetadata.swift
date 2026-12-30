// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

import Foundation
import SPFKAudioBase
import SPFKBase
import SPFKMetadataBase
internal import SPFKMetadataC

/// An audio file's metadata as each container stores it, none merged into another: a WAV's or CAF's
/// ID3 tag and INFO list apart, and the XMP packet as written rather than one built from the tags.
public struct StoredAudioMetadata: Sendable {
    public let fileType: AudioFileType?

    /// The ID3 tag on WAV and CAF, and the format's own tags elsewhere.
    public var tags = TagProperties()

    /// A WAV's INFO fields, those no ``TagKey`` maps held as custom tags, or a CAF's `info` strings
    /// likewise. Empty for other formats.
    public var info = TagProperties()

    /// The tags an Apple Loop's own chunk states. The file's readers show them where ``tags`` and
    /// ``info`` hold none, but they are Apple's and not a copy to compare with either.
    public var appleLoop = TagData()

    /// The BEXT chunk. Nil for a CAF, which keeps BEXT in its iXML.
    public var bext: BEXTDescription?

    public var iXML: String?

    /// The packet a WAV, MP3 or CAF stores (``StoredXMPPacketWrite/storedPacket(in:)``); nil elsewhere.
    public var xmpPacket: String?

    public init(fileType: AudioFileType?) {
        self.fileType = fileType
    }

    /// Reads without writing. Throws when the file is missing or a WAV or CAF can't be opened; a file
    /// of another format whose tags TagLib can't read has empty ``tags``.
    public init(url: URL) throws {
        guard url.exists else { throw MetadataError.openFailed(url) }

        self.init(fileType: AudioFileType(url: url))

        if fileType == .wav {
            try readWave(url)
            return
        }

        if fileType == .caf {
            try readCAF(url)
            return
        }

        let tagFile = TagFile(path: url.path)

        if tagFile.load() {
            for (key, value) in tagFile.dictionary as? [String: String] ?? [:] {
                tags.set(taglibKey: key, value: value)
            }

            if fileType == .mp3 { xmpPacket = tagFile.xmpPacket.flatMap { $0.isEmpty ? nil : $0 } }
        }

        if fileType == .flac {
            let flacFile = FlacFileC(path: url.path)

            if flacFile.load() {
                bext = flacFile.bextDescription?.validated()
                iXML = flacFile.iXML
            }
        }
    }

    private mutating func readCAF(_ url: URL) throws {
        let cafFile = CAFFileC(path: url.path)
        guard cafFile.loadTags() else { throw MetadataError.openFailed(url) }

        for (key, value) in cafFile.id3Properties as? [String: String] ?? [:] {
            tags.set(taglibKey: key, value: value)
        }

        let strings = cafFile.infoDictionary as? [String: String] ?? [:]
        info.data = TagData(cafInfo: strings)
        info.customTags = RIFFInfoFields(cafInfo: strings).fields
        appleLoop = cafFile.loopTags
        iXML = cafFile.iXML
        xmpPacket = cafFile.xmpPacket.flatMap { $0.isEmpty ? nil : $0 }
    }

    private mutating func readWave(_ url: URL) throws {
        let waveFile = WaveFileC(path: url.path)
        guard waveFile.loadTags() else { throw MetadataError.openFailed(url) }

        for (key, value) in waveFile.id3Properties as? [String: String] ?? [:] {
            tags.set(taglibKey: key, value: value)
        }

        for (id, value) in waveFile.infoDictionary as? [String: String] ?? [:] {
            if let key = InfoFrameKey(value: id), TagKey(infoFrame: key) != nil {
                info.set(infoFrame: key, value: value)
            } else {
                info.customTags[id] = value
            }
        }

        bext = waveFile.bextDescription?.validated()
        iXML = waveFile.iXML
        xmpPacket = StoredXMPPacketWrite.storedPacket(in: url).flatMap { $0.isEmpty ? nil : $0 }
    }
}
