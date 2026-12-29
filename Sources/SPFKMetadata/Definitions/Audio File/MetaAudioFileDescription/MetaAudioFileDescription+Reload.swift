// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

import Foundation
import SPFKBase
import SPFKMetadataBase
internal import SPFKMetadataC

extension MetaAudioFileDescription {
    /// Re-reads the file's tags and, for WAV, FLAC and CAF, its BEXT and iXML, leaving markers, artwork,
    /// the audio format and URL properties as they are. What it reads is no longer in
    /// ``readStatus``.
    ///
    /// For after a write that changes those fields behind this description's back -- an XMP write
    /// on WAV, AIFF or MP3 exports into them.
    public mutating func reloadEmbeddedMetadata() throws {
        switch fileType {
        case .wav:
            let waveFile = WaveFileC(path: url.path)

            guard waveFile.loadTags() else {
                throw MetadataError.openFailed(url)
            }

            let audioProperties = tagProperties.audioProperties
            tagProperties = TagProperties()
            tagProperties.audioProperties = audioProperties
            iXMLMetadata = nil
            bextDescription = nil
            riffInfoFields = nil

            readEmbeddedMetadata(from: waveFile)
            readStatus.failed.subtract([.tags, .bext, .ixml])

        case .caf:
            let cafFile = CAFFileC(path: url.path)

            guard cafFile.loadTags() else {
                throw MetadataError.openFailed(url)
            }

            let audioProperties = tagProperties.audioProperties
            tagProperties = TagProperties()
            readEmbeddedMetadata(from: cafFile)
            tagProperties.audioProperties = audioProperties ?? tagProperties.audioProperties
            readStatus.failed.subtract([.tags, .bext, .ixml])

        default:
            let audioProperties = tagProperties.audioProperties
            tagProperties = try TagProperties(url: url)
            tagProperties.audioProperties = tagProperties.audioProperties ?? audioProperties
            readStatus.failed.remove(.tags)

            if fileType == .flac {
                let flacFile = FlacFileC(path: url.path)

                guard flacFile.load() else {
                    throw MetadataError.openFailed(url)
                }

                iXMLMetadata = nil
                bextDescription = nil
                readEmbeddedMetadata(from: flacFile)
                readStatus.failed.subtract([.bext, .ixml])
            }
        }
    }

    /// iXML as stored, BEXT, the INFO and ID3 tags and the INFO fields no tag maps. Adds to
    /// `tagProperties` rather than replacing it.
    mutating func readEmbeddedMetadata(from waveFile: WaveFileC) {
        if let xml = waveFile.iXML {
            iXMLMetadata = xml
        }

        bextDescription = waveFile.bextDescription?.validated()

        riffInfoFields = tagProperties.load(waveFile: waveFile)
    }

    /// A CAF's `info` and ID3 tags, its iXML as stored and the BEXT within it.
    mutating func readEmbeddedMetadata(from cafFile: CAFFileC) {
        iXMLMetadata = cafFile.iXML
        bextDescription = cafFile.parsedBEXT
        riffInfoFields = tagProperties.load(cafFile: cafFile)
    }

    /// FLAC's iXML and BEXT APPLICATION blocks, iXML as stored.
    mutating func readEmbeddedMetadata(from flacFile: FlacFileC) {
        if let xml = flacFile.iXML {
            iXMLMetadata = xml
        }

        if let bext = flacFile.parsedBEXT {
            bextDescription = bext
        }
    }
}
