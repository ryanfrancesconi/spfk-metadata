// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

import Foundation
import SPFKMetadataBase
internal import SPFKMetadataC

extension MetaAudioFileDescription {
    /// Version 1 reads WAV INFO text that isn't valid UTF-8 as Latin-1, where earlier reads
    /// returned it empty, and keeps an INFO date that extends the ID3 one, where earlier reads
    /// kept the ID3 year. Version 2 reads a CAF, where earlier reads found nothing. Version 3
    /// reads an Apple Loop's own strings.
    public static let currentTagReaderVersion = 3

    /// The first version whose read of a WAV is not stale.
    private static let waveTextReaderVersion = 1

    /// The first version that reads a CAF. What a row it read lacks was removed.
    private static let cafReaderVersion = 2

    /// The first version whose read of a CAF is not stale.
    private static let appleLoopReaderVersion = 3

    /// Whether these are a WAV's or a CAF's tags read by an older reader. A WAV's may have read a
    /// value as empty or a date short, or read the INFO fields no tag maps as custom tags; only a
    /// description holding a custom tag can be the second. A CAF's read nothing at all, or
    /// not its Apple Loops strings.
    public var hasStaleTagRead: Bool {
        switch fileType {
        case .wav: hasStaleTextRead || (riffInfoFields == nil && tagProperties.customTags.isNotEmpty)
        case .caf: (tagReaderVersion ?? 0) < Self.appleLoopReaderVersion
        default: false
        }
    }

    private var hasStaleTextRead: Bool {
        guard (tagReaderVersion ?? 0) < Self.waveTextReaderVersion else { return false }
        return tagProperties.tags[.date] != nil || tagProperties.tags.values.contains("")
            || tagProperties.customTags.values.contains("")
    }

    /// Fills each tag held empty with the file's value and replaces a held date the file's
    /// extends, leaving every other value alone, and stamps ``tagReaderVersion``. Where
    /// ``riffInfoFields`` is nil, reads them and drops each custom tag the file holds as one of
    /// them rather than in ID3. A CAF never read takes every value it lacks: tags, BEXT, iXML,
    /// markers and artwork; one read without its Apple Loops strings takes only those. False,
    /// changing nothing, when the file can't be read.
    public mutating func refreshStaleTagRead() -> Bool {
        if fileType == .caf {
            let cafFile = CAFFileC(path: url.path)
            let wasRead = (tagReaderVersion ?? 0) >= Self.cafReaderVersion
            guard url.exists, wasRead ? cafFile.loadTags() : cafFile.load() else { return false }

            if wasRead {
                tagProperties.data.fillMissing(fromAppleLoop: cafFile.loopTags)
            } else {
                takeMissingValues(from: cafFile)
            }

            tagReaderVersion = Self.currentTagReaderVersion
            return true
        }

        let waveFile = WaveFileC(path: url.path)
        guard url.exists, waveFile.loadTags() else { return false }

        var read = TagProperties()
        let fields = read.load(waveFile: waveFile)

        recoverStaleText(from: read)

        if riffInfoFields == nil {
            moveINFOFields(fields, from: waveFile)
        }

        tagReaderVersion = Self.currentTagReaderVersion
        return true
    }

    /// Whether this is a WAV whose INFO fields were never read: a description stored before they
    /// existed.
    public var lacksINFOFields: Bool {
        fileType == .wav && riffInfoFields == nil
    }

    /// Reads the INFO fields of a WAV that ``lacksINFOFields``, dropping each custom tag the file
    /// holds as one of them rather than in ID3. False, changing nothing, when there is nothing to
    /// read or the file can't be read. For a description holding no unsaved edit.
    public mutating func readINFOFields() -> Bool {
        guard lacksINFOFields else { return false }

        let waveFile = WaveFileC(path: url.path)
        guard url.exists, waveFile.loadTags() else { return false }

        var read = TagProperties()
        moveINFOFields(read.load(waveFile: waveFile), from: waveFile)
        return true
    }

    private mutating func moveINFOFields(_ fields: RIFFInfoFields, from waveFile: WaveFileC) {
        let storedID3 = waveFile.id3Properties as? [String: String] ?? [:]
        tagProperties = tagProperties.removingCustomTags(namingFieldsIn: fields, storedID3: storedID3)
        riffInfoFields = fields
    }

    private mutating func recoverStaleText(from read: TagProperties) {
        for (key, value) in tagProperties.tags where value.isEmpty {
            if let stored = read.tags[key], !stored.isEmpty { tagProperties.tags[key] = stored }
        }

        for (key, value) in tagProperties.customTags where value.isEmpty {
            if let stored = read.customTags[key], !stored.isEmpty { tagProperties.customTags[key] = stored }
        }

        if let date = tagProperties.tags[.date], let stored = read.tags[.date], stored.extends(date) {
            tagProperties.tags[.date] = stored
        }
    }

    /// Whether ``refreshStaleTagRead()`` would recover text, for a description whose pending edit
    /// it must not touch; nil when no text is stale or the file can't be read. Nil for a CAF, whose
    /// save takes what the row lacks. Reads the file; changes nothing.
    public func staleTagReadRecoversText() -> Bool? {
        guard fileType == .wav, hasStaleTextRead else { return nil }

        let waveFile = WaveFileC(path: url.path)
        guard url.exists, waveFile.loadTags() else { return nil }

        var read = TagProperties()
        read.load(waveFile: waveFile)

        var refreshed = self
        refreshed.recoverStaleText(from: read)
        return refreshed.tagProperties.data != tagProperties.data
    }
}
