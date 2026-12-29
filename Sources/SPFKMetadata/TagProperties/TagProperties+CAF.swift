// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

import Foundation
import SPFKMetadataBase
internal import SPFKMetadataC

extension TagProperties {
    /// The `info` strings, then the ID3 tag over them (``loadID3(_:)``), and the audio properties.
    /// Returns the `info` keys no tag maps, as a WAV's load does.
    @discardableResult
    mutating func load(cafFile: CAFFileC) -> RIFFInfoFields {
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
