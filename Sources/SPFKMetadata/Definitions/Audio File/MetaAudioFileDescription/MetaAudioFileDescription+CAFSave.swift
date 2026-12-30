// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

import Foundation
import SPFKBase
import SPFKMetadataBase
internal import SPFKMetadataC

extension MetaAudioFileDescription {
    /// Each component of `writable` that differs from the file's. Returns those that failed, and what
    /// to tell of a save that did not; throws when nothing could be saved.
    ///
    /// BEXT and iXML are one chunk, so either one writes it from both, and the description then
    /// holds what the chunk does. It then also holds each tag the file still states in its Apple
    /// Loops chunk, where a removal did not reach it.
    mutating func saveCAF(
        _ writable: Set<MetadataComponent>, storedXMPPacket: StoredXMPPacketWrite
    ) throws -> (failed: Set<MetadataComponent>, notes: Set<MetadataSaveNote>) {
        let stored = CAFFileC(path: url.path)
        guard stored.loadTags() else { throw MetadataError.saveFailed(url) }

        let file = CAFFileC.componentWriter(path: url.path)
        storedXMPPacket.apply { file.xmpNeedsSave = true; file.xmpPacket = $0 }

        if writable.contains(.tags) {
            file.setTagChanges(tagProperties, infoFields: riffInfoFields, storedIn: stored)
        }

        if writable.contains(.artwork) {
            file.artworkNeedsSave = true
            file.tagPicture = pictureRefToWrite.flatMap { TagPicture(picture: $0) }
        }

        if writable.contains(.markers) {
            file.setMarkers(markerCollection.markerDescriptions)
        }

        var failed: Set<MetadataComponent> = []

        if !writable.isDisjoint(with: [.bext, .ixml]) {
            failed = setProductionChunk(on: file, storedIn: stored)
        }

        if !file.save() {
            guard !file.failedComponents.contains(.container) else { throw file.refusalError }
            failed.formUnion(file.failedComponents.failedWrites)
        }

        failed.formIntersection(writable.union([.xmp]))

        if file.iXMLNeedsSave, failed.isDisjoint(with: [.bext, .ixml]) {
            iXMLMetadata = file.iXML
            bextDescription = file.bextDescription(sampleRate: bextDescription?.sampleRate ?? stored.audioPropertiesC?.sampleRate)
        }

        var notes: Set<MetadataSaveNote> = []

        if writable.contains(.tags), !failed.contains(.tags) {
            let loop = file.savedLoop(over: stored)
            if loop.lacksEdit(to: tagProperties, storedIn: stored) { notes.insert(.appleLoopNotUpdated) }
            tagProperties.data.fillMissing(fromAppleLoop: loop.loopTags)
        }

        if writable.contains(.artwork), !failed.contains(.artwork), pictureRefToWrite == nil {
            artwork.cgImage = nil
        }

        return (failed, notes)
    }

    /// The iXML text with the BEXT merged in, where either differs from the file's. The components
    /// that failed: both when the text has no place for the BEXT, which writing it would then lose.
    private func setProductionChunk(on file: CAFFileC, storedIn stored: CAFFileC) -> Set<MetadataComponent> {
        let isUnedited = IXMLMetadata.isUnedited(iXMLMetadata, stored: stored.iXML)

        do {
            let xml = try IXMLMetadata.merging(
                bextDescription, stored: stored.bextDescription(), into: isUnedited ? stored.iXML : iXMLMetadata
            )
            file.iXMLNeedsSave = !IXMLMetadata.isUnedited(xml, stored: stored.iXML)
            file.iXML = xml
            return []
        } catch {
            Log.error("BEXT not merged into the iXML of \(url.lastPathComponent):", error.refusals)
            return [.bext, .ixml]
        }
    }
}
