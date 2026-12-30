// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

import Foundation
import SPFKMetadataBase
internal import SPFKMetadataC

extension CAFFileC {
    /// iXML's `<BEXT>` element, validated: a CAF has no BEXT chunk.
    var parsedBEXT: BEXTDescription? {
        bextDescription(sampleRate: audioPropertiesC?.sampleRate)
    }

    func bextDescription(sampleRate: Double? = nil) -> BEXTDescription? {
        guard let iXML, let ixml = try? IXMLMetadata(xml: iXML) else { return nil }

        var bext = BEXTDescription(ixmlMetadata: ixml)?.validated()
        bext?.sampleRate = sampleRate
        return bext
    }

    /// The Apple Loops chunk's strings as tags.
    var loopTags: TagData {
        TagData(appleLoop: loopStrings as? [String: String] ?? [:])
    }

    /// The point markers and the regions.
    var markerCollection: AudioMarkerDescriptionCollection {
        let points = (markers as? [AudioMarker] ?? []).map(AudioMarkerDescription.init(riffMarker:))
        let ranges = (regions as? [ChapterMarker] ?? []).map {
            var description = AudioMarkerDescription(chapterMarker: $0)
            description.markerType = .region
            return description
        }

        return AudioMarkerDescriptionCollection(markerDescriptions: points + ranges)
    }
}
