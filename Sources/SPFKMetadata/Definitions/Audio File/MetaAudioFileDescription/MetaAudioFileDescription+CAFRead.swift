// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

import Foundation
import SPFKAudioBase
import SPFKBase
import SPFKMetadataBase
internal import SPFKMetadataC

extension MetaAudioFileDescription {
    /// Fills in each value the description lacks from `cafFile`; one it holds is an edit and wins.
    /// For a description made before CAF was read, whose missing values were never seen, let alone
    /// removed.
    mutating func takeMissingValues(from cafFile: CAFFileC) {
        var read = MetaAudioFileDescription(url: url, fileType: fileType)
        read.readEmbeddedMetadata(from: cafFile)

        tagProperties.audioProperties = tagProperties.audioProperties ?? read.tagProperties.audioProperties
        tagProperties.tags.merge(read.tagProperties.tags) { held, _ in held }

        let heldNames = Set(tagProperties.customTags.keys.map { $0.uppercased() })
        for (name, value) in read.tagProperties.customTags where !heldNames.contains(name.uppercased()) {
            tagProperties.customTags[name] = value
        }

        var fields = read.riffInfoFields ?? RIFFInfoFields()
        fields.fields.merge(riffInfoFields?.fields ?? [:]) { _, held in held }
        riffInfoFields = fields

        iXMLMetadata = Self.iXML(iXMLMetadata, over: read.iXMLMetadata)
        bextDescription = bextDescription?.takingMissingFields(from: read.bextDescription) ?? read.bextDescription

        let held = markerCollection.markerDescriptions
        let missing = cafFile.markerCollection.markerDescriptions.filter { marker in
            !held.contains { $0.hasSameContent(as: marker) }
        }

        // An ID both use names two different markers, so the file's take new ones.
        markerCollection.update(markerDescriptions: held.isEmpty ? missing : held + missing.map {
            var marker = $0
            marker.markerID = nil
            return marker
        })

        if artwork.cgImage == nil, !artwork.isRemoval, let pictureRef = cafFile.tagPicture?.pictureRef {
            // A parse without artwork leaves the path there for display.
            if artwork.description == url.path { artwork.description = nil }
            artwork.pictureRef = pictureRef
        }
    }

    /// `stored` with each element `held` has a value for set to it. `held` alone when either does
    /// not parse.
    private static func iXML(_ held: String?, over stored: String?) -> String? {
        guard let held, held.isNotEmpty else { return stored }
        guard let stored, stored.isNotEmpty, let document = try? IXMLMetadata(xml: held) else { return held }

        var patch = IXMLElementPatch(set: document.elementValues.filter { $0.value.isNotEmpty })

        do {
            return try patch.applied(to: stored)
        } catch {
            // Elements the stored document has no place for, such as a track beyond its last.
            Log.error("iXML elements not merged:", error.refusals)
            for refusal in error.refusals { patch.set[refusal.path] = nil }
        }

        return (try? patch.applied(to: stored)) ?? held
    }
}

extension BEXTDescription {
    /// Each field nil here, or a version of 0, taken from `other`.
    fileprivate func takingMissingFields(from other: BEXTDescription?) -> BEXTDescription {
        guard let other else { return self }

        var result = self
        result.version = version == 0 ? other.version : version
        result.sequenceDescription = sequenceDescription ?? other.sequenceDescription
        result.umid = umid ?? other.umid
        result.codingHistory = codingHistory ?? other.codingHistory
        result.originator = originator ?? other.originator
        result.originatorReference = originatorReference ?? other.originatorReference
        result.originationDate = originationDate ?? other.originationDate
        result.originationTime = originationTime ?? other.originationTime
        result.sampleRate = sampleRate ?? other.sampleRate

        if timeReferenceLow == nil, timeReferenceHigh == nil {
            result.timeReferenceLow = other.timeReferenceLow
            result.timeReferenceHigh = other.timeReferenceHigh
        }

        let loudness = loudnessDescription
        let stored = other.loudnessDescription
        result.loudnessDescription = LoudnessDescription(
            loudnessIntegrated: loudness.loudnessIntegrated ?? stored.loudnessIntegrated,
            loudnessRange: loudness.loudnessRange ?? stored.loudnessRange,
            maxTruePeakLevel: loudness.maxTruePeakLevel ?? stored.maxTruePeakLevel,
            maxMomentaryLoudness: loudness.maxMomentaryLoudness ?? stored.maxMomentaryLoudness,
            maxShortTermLoudness: loudness.maxShortTermLoudness ?? stored.maxShortTermLoudness
        )
        return result
    }
}
