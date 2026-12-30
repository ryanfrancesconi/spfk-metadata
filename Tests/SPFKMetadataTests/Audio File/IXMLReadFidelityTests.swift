// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

import Foundation
import SPFKAudioBase
import SPFKBase
import SPFKBaseTesting
import SPFKMetadataBase
import SPFKTesting
import SPFKXML
import Testing

@testable import SPFKMetadata
@testable import SPFKMetadataC

/// An iXML value's edge whitespace and line breaks survive a read and an unrelated save.
@Suite(.tags(.file))
class IXMLReadFidelityTests: BinTestCase {
    private static let note = "  a\nb  "
    private static let chunk = "<BWFXML><PROJECT>p</PROJECT><NOTE>\(note)</NOTE></BWFXML>"

    private func noteText(in xml: String?) throws -> String? {
        try MarkupDocument(xml: #require(xml)).root.first("NOTE")?.text
    }

    private func rawChunk(at url: URL) -> String? {
        if AudioFileType(url: url) == .flac {
            let file = FlacFileC(path: url.path)
            #expect(file.load())
            return file.iXML
        }

        let file = WaveFileC(path: url.path)
        #expect(file.load())
        return file.iXML
    }

    @Test(arguments: [TestBundleResources.shared.tabla_wav, TestBundleResources.shared.tabla_flac])
    func noteWhitespaceSurvivesReadAndSave(url: URL) async throws {
        let tmpfile = try copyToBin(url: url)

        var seeded = try await MetaAudioFileDescription(parsing: tmpfile)
        seeded.iXMLMetadata = Self.chunk
        try seeded.save()
        #expect(try noteText(in: rawChunk(at: tmpfile)) == Self.note)

        var parsed = try await MetaAudioFileDescription(parsing: tmpfile)
        #expect(try noteText(in: parsed.iXMLMetadata) == Self.note)

        parsed.set(tag: .title, value: "Edited")
        try parsed.save()

        #expect(try noteText(in: rawChunk(at: tmpfile)) == Self.note)
    }
}
