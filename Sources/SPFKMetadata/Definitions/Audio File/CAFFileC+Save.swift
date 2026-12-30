// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

import Foundation
import SPFKAudioBase
import SPFKMetadataBase
internal import SPFKMetadataC

extension CAFFileC {
    /// A writer that changes nothing until a component's flag is set.
    static func componentWriter(path: String) -> CAFFileC {
        let file = CAFFileC(path: path)
        file.tagsNeedsSave = false
        file.artworkNeedsSave = false
        file.iXMLNeedsSave = false
        file.markersNeedsSave = false
        return file
    }

    /// Why `save()` left the file as it was.
    var refusalError: MetadataError {
        let url = URL(fileURLWithPath: path)

        return switch refusal {
        case .unfinishedRecording: .unwritable(.unfinishedRecording, url)
        case .malformedChunks: .unwritable(.malformedChunks, url)
        default: .saveFailed(url)
        }
    }

    /// Runs `save()`, throwing its refusal, or `failure` when it wrote the file without a component.
    func save(orThrow failure: MetadataError) throws {
        guard !save() else { return }
        throw refusal == .none ? failure : refusalError
    }

    /// What a save of `tags` and `infoFields` writes over the file's, `stored` being its
    /// `loadTags()`: each `info` string whose tag or field differs, and the whole ID3 property map
    /// when any text does. The rating alone changes only its own frame. Nothing when nothing differs.
    ///
    /// A tag only the Apple Loops chunk holds is written once an edit changes it, never copied as it
    /// is: the chunk stays its one source, so what Logic Pro later writes there shows. The chunk takes
    /// the edit too, where it can (``setLoopChanges(_:storedIn:)``).
    ///
    /// With nil `infoFields`, every `info` key no tag maps is left as the file has it.
    func setTagChanges(_ tags: TagProperties, infoFields: RIFFInfoFields?, storedIn stored: CAFFileC) {
        setLoopChanges(tags, storedIn: stored)

        var storedTags = TagProperties()
        let storedFields = storedTags.loadOwnTags(cafFile: stored)
        let shownTags = tags
        var tags = tags
        tags.data = tags.data.removingUnedited(appleLoop: stored.loopTags, stored: storedTags.data)

        let fieldChanges = (infoFields?.infoChanges(from: storedFields) ?? [:])
            .filter { RIFFInfoFields.isCAFField($0.key) }
            .merging(shownTags.cafInfo(of: infoFields?.tagsToMirror ?? [])) { $1 }

        var storedText = storedTags.data
        var text = tags.data
        storedText.tags[.rating] = nil
        text.tags[.rating] = nil

        let rating = tags[.rating]
        guard storedText != text || fieldChanges.isNotEmpty || storedTags[.rating] != rating else { return }

        tagsNeedsSave = true

        guard storedText != text else {
            id3Properties = NSMutableDictionary(dictionary: stored.id3Properties)
            id3Properties[TagKey.rating.taglibKey] = rating
            infoDictionary = NSMutableDictionary(dictionary: fieldChanges)
            return
        }

        let changed = Set(TagKey.allCases.filter { tags.tags[$0] != storedTags.tags[$0] })
        id3Properties = NSMutableDictionary(dictionary: tags.tagLibPropertyMap)
        infoDictionary = NSMutableDictionary(dictionary: tags.cafInfo(of: changed).merging(fieldChanges) { $1 })
    }

    /// The Apple Loops strings that the edit from the tags in `stored` to `tags` changes. Without a
    /// loop, or a change to one of its strings, nothing.
    func setLoopChanges(_ tags: TagProperties, storedIn stored: CAFFileC) {
        guard let strings = stored.loopStrings as? [String: String], strings.isNotEmpty else { return }

        var storedTags = TagProperties()
        storedTags.load(cafFile: stored)

        let changes = AppleLoopKey.changes(to: strings, from: storedTags.data, to: tags.data)
        guard changes.isNotEmpty else { return }

        loopNeedsSave = true
        loopStrings = NSMutableDictionary(dictionary: strings.merging(changes) { $1 })
    }

    /// The Apple Loops strings once saved: those written, or `stored`'s where none were.
    func savedLoop(over stored: CAFFileC) -> CAFFileC {
        loopNeedsSave && !failedComponents.contains(.loop) ? self : stored
    }

    /// Whether these Apple Loops strings, the file's once saved, miss part of an edit from the tags in
    /// `stored` to `tags`.
    func lacksEdit(to tags: TagProperties, storedIn stored: CAFFileC) -> Bool {
        guard let strings = loopStrings as? [String: String], strings.isNotEmpty else { return false }

        var storedTags = TagProperties()
        storedTags.load(cafFile: stored)
        return AppleLoopKey.lacksEdit(in: strings, from: storedTags.data, to: tags.data)
    }

    /// A description with an end time is a region, any other a point.
    func setMarkers(_ descriptions: [AudioMarkerDescription]) {
        let isRegion = { (description: AudioMarkerDescription) in description.endTime.map { $0 > description.startTime } ?? false }

        markersNeedsSave = true
        markers = descriptions.filter { !isRegion($0) }.map { $0.audioMarker(markerID: $0.markerID ?? -1, fileType: .caf) }
        regions = descriptions.filter(isRegion).map(\.colorEncodedChapterMarker)
    }
}

extension CAFFileComponents {
    /// The components a failed `save()` could not write, short of the whole file. The BEXT is part
    /// of the iXML, and the rating of the tags.
    var failedWrites: Set<MetadataComponent> {
        var result = Set<MetadataComponent>()
        if contains(.tags) { result.formUnion([.tags, .rating]) }
        if contains(.artwork) { result.insert(.artwork) }
        if contains(.XMP) { result.insert(.xmp) }
        if contains(.IXML) { result.formUnion([.bext, .ixml]) }
        if contains(.markers) { result.insert(.markers) }
        return result
    }

    /// What a save of `attempted` throws when it wrote the file but not these components.
    func incompleteSave(attempted: Set<MetadataComponent>, url: URL) -> MetadataError {
        let failed = failedWrites.intersection(attempted)
        return .incompleteSave(
            written: attempted.subtracting(failed),
            failures: MetadataComponent.allCases.filter(failed.contains).map { .writeFailed($0, url) }
        )
    }
}

extension TagProperties {
    /// The `info` strings that hold `keys` as these tags do, an empty value removing its key.
    func cafInfo(of keys: Set<TagKey>) -> [String: String] {
        var info: [String: String] = [:]

        for infoKey in CAFInfoKey.allCases {
            guard let tag = infoKey.tagKey, tag != .date, keys.contains(tag) else { continue }
            info[infoKey.rawValue] = tags[tag] ?? ""
        }

        return keys.contains(.date) ? info.merging(CAFInfoKey.values(forDate: tags[.date])) { $1 } : info
    }
}
