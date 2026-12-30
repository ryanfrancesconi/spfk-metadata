// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

import Foundation
import SPFKAudioBase
import SPFKMetadataBase
internal import SPFKMetadataC

extension TagProperties {
    /// The file's own tags (``loadOwnTags(cafFile:)``), then an Apple Loop's strings where it has no
    /// tag of its own.
    @discardableResult
    mutating func load(cafFile: CAFFileC) -> RIFFInfoFields {
        let fields = loadOwnTags(cafFile: cafFile)
        data.fillMissing(fromAppleLoop: cafFile.loopTags)
        return fields
    }

    /// The `info` strings, then the ID3 tag over them (``loadID3(_:)``), and the audio properties.
    /// Returns the `info` keys no tag maps, as a WAV's load does.
    mutating func loadOwnTags(cafFile: CAFFileC) -> RIFFInfoFields {
        if let value = cafFile.audioPropertiesC {
            audioProperties = AudioFormatProperties(cObject: value)
        }

        let info = cafFile.infoDictionary as? [String: String] ?? [:]
        merge(data: TagData(cafInfo: info))

        var fields = RIFFInfoFields(cafInfo: info)
        fields.infoTitle = loadID3(cafFile.id3Properties as? [String: String] ?? [:])
        return fields
    }
}

extension TagProperties {
    /// The encoder's priming and padding, wrong for any other encode.
    private static let gaplessTags = ["ITUNSMPB", "COMMENT:ITUNSMPB"]

    /// Writes what differs from the file's. With nil `infoFields`, every `info` key no tag maps is
    /// left as the file has it.
    func saveCAF(to url: URL, infoFields: RIFFInfoFields?, storedXMPPacket: StoredXMPPacketWrite) throws {
        let stored = CAFFileC(path: url.path)
        guard stored.loadTags() else { throw MetadataError.writeFailed(.tags, url) }

        let file = CAFFileC.componentWriter(path: url.path)
        file.setTagChanges(self, infoFields: infoFields, storedIn: stored)
        storedXMPPacket.apply { file.xmpNeedsSave = true; file.xmpPacket = $0 }

        guard file.save() else {
            guard !file.failedComponents.contains(.container) else { throw file.refusalError }

            let attempted: Set<MetadataComponent> = storedXMPPacket == .keep ? [.tags, .rating] : [.tags, .rating, .xmp]
            throw file.failedComponents.incompleteSave(attempted: attempted, url: url)
        }
    }

    /// ``copyTags(from:to:)`` where either file is a CAF. Between two, the `info` strings no tag
    /// maps are copied too.
    static func copyCAFTags(from source: URL, to destination: URL) throws {
        do {
            var tags = TagProperties()
            var fields: RIFFInfoFields?

            if AudioFileType(url: source) == .caf {
                let cafFile = CAFFileC(path: source.path)
                guard cafFile.loadTags() else { throw MetadataError.readFailed(.tags, source) }
                fields = tags.load(cafFile: cafFile)
            } else {
                try tags.load(url: source)
            }

            for key in tags.customTags.keys where gaplessTags.contains(key.uppercased()) {
                tags.customTags[key] = nil
            }

            guard !tags.tags.isEmpty || !tags.customTags.isEmpty || fields?.fields.isEmpty == false else { return }

            if AudioFileType(url: destination) == .caf {
                try tags.saveCAF(to: destination, infoFields: fields, storedXMPPacket: .keep)
            } else {
                try tags.save(to: destination)
            }
        } catch let error as MetadataError {
            if case .unwritable = error { throw error }
            throw MetadataError.copyFailed(.tags, from: source, to: destination)
        }
    }

    /// Every tag and `info` field, with the artwork and XMP packet the same ID3 tag holds. An `info`
    /// key that describes the encoding or is private stays, and so does an Apple Loop's chunk.
    static func removeAllCAFTags(in url: URL) throws {
        let stored = CAFFileC(path: url.path)
        guard stored.loadTags() else { throw MetadataError.removeFailed(.tags, url) }

        let names = (stored.infoDictionary as? [String: String] ?? [:]).keys.filter {
            RIFFInfoFields.isCAFField($0) || CAFInfoKey(rawValue: $0)?.tagKey != nil
        }

        let file = CAFFileC.componentWriter(path: url.path)
        file.tagsNeedsSave = true
        file.artworkNeedsSave = true
        file.xmpNeedsSave = true
        for name in names { file.infoDictionary[name] = "" }
        try file.save(orThrow: .removeFailed(.tags, url))
    }
}
