// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

import Foundation
import SPFKBase
import SPFKBaseTesting
import SPFKMetadataBase
import SPFKMetadataC
import SPFKTesting
import Testing

@testable import SPFKMetadata

/// Every component `CAFFileC` saves is written and the rest - the file's other components, other
/// applications' ID3 frames, info strings, typed markers and chunks - left as it was.
@Suite(.tags(.file, .metadataSafetyNet))
final class SafetyNetCAFTests: BinTestCase {
    static let cases = SafetyNetCase.cases(
        rows: [SafetyNetRow.caf, SafetyNetRow.cafAAC],
        kinds: [.k0, .k1, .k2, .k4, .k5, .k6, .k7, .k8, .k12, .k15, .k17]
    )

    @Test(arguments: cases)
    func onlyTheEditedComponentChanges(_ testCase: SafetyNetCase) async throws {
        let row = testCase.row
        let kind = testCase.kind
        let url = try prepare(row)

        let owned = row.components.sorted { $0.rawValue < $1.rawValue }.flatMap(row.items(for:))
        let items = [.audio] + owned + row.foreignItems.map(\.item) + (kind == .k0 ? [.wholeFile] : [])

        let before = try await SafetyNetSnapshot(of: url, items: items)
        try before.requirePresent(items, row: row)

        try save(kind, to: url)

        let after = try await SafetyNetSnapshot(of: url, items: items)

        for item in items {
            let isWritten = row.component(of: item).map(kind.written.contains) ?? false

            switch isWritten ? try item.written(by: kind, after: after) : item.unownedWrite(by: kind, row: row) {
            case .unchanged:
                SafetyNetSnapshot.expectUnchanged(item, before: before, after: after, row: row, kind: kind)
            case let .value(value):
                SafetyNetSnapshot.expectWritten(item, value, after: after, row: row, kind: kind)
            case .unpredictable:
                break
            }
        }
    }

    /// The base fixture with every component written by `CAFFileC`, then the foreign data planted.
    private func prepare(_ row: SafetyNetRow) throws -> URL {
        let url = bin.appendingPathComponent("\(row.name).caf")
        try FileManager.default.copyItem(at: row.fixture, to: url)
        try row.convert?(url)

        let file = CAFFileC(path: url.path)
        try #require(file.load())
        file.infoDictionary["title"] = SafetyNetSetup.title
        file.id3Properties["TITLE"] = SafetyNetSetup.title
        file.id3Properties["ALBUM"] = "Safety Net Album"
        file.id3Properties[SafetyNetSetup.customTagKey] = SafetyNetSetup.customTagValue
        file.id3Properties["RATING"] = SafetyNetSetup.rating
        file.tagPicture = try frontCover(TestBundleResources.shared.sharksandwich)
        file.iXML = SafetyNetSetup.iXML
        file.xmpPacket = SafetyNetSetup.packet
        file.xmpNeedsSave = true
        file.markers = SafetyNetSetup.markers.map { $0.audioMarker(markerID: -1, fileType: .caf) }
        file.regions = [ChapterMarker(name: "Setup Region", startTime: 0.2, endTime: 0.5)]
        try #require(file.save())

        try row.plant?(url)
        return url
    }

    private func frontCover(_ url: URL) throws -> TagPicture {
        let picture = try SafetyNetSetup.picture(url)
        picture.pictureType = "Front Cover"
        return try #require(TagPicture(picture: picture))
    }

    /// `kind`'s edit through the loaded file, with only its components flagged; every component
    /// flagged and nothing edited for K0.
    private func save(_ kind: SaveKind, to url: URL) throws {
        let file = CAFFileC(path: url.path)
        try #require(file.load())

        let written = kind.written
        file.tagsNeedsSave = kind == .k0 || !written.isDisjoint(with: [.tags, .rating])
        file.artworkNeedsSave = kind == .k0 || written.contains(.artwork)
        file.iXMLNeedsSave = kind == .k0 || written.contains(.iXML)
        file.markersNeedsSave = kind == .k0 || written.contains(.markers)
        file.xmpNeedsSave = kind == .k0 || written.contains(.packet)

        if written.contains(.tags) {
            file.infoDictionary["title"] = SafetyNetEdit.title
            file.id3Properties["TITLE"] = SafetyNetEdit.title
            file.id3Properties[SafetyNetSetup.customTagKey] = SafetyNetEdit.customTagValue
        }

        if written.contains(.rating) { file.id3Properties["RATING"] = SafetyNetEdit.rating }

        if written.contains(.artwork) {
            file.tagPicture = kind.removesArtwork ? nil : try frontCover(TestBundleResources.shared.songbird)
        }

        if written.contains(.iXML) {
            file.iXML = file.iXML?.replacingOccurrences(of: SafetyNetSetup.iXMLProject, with: SafetyNetEdit.iXMLProject)
        }

        if written.contains(.markers) {
            file.markers = kind.removesMarkers ? nil : SafetyNetEdit.markers.map { $0.audioMarker(markerID: -1, fileType: .caf) }
            file.regions = nil
        }

        if written.contains(.packet) { file.xmpPacket = kind == .k17 ? nil : SafetyNetEdit.packet }

        #expect(file.save())
        #expect(file.failedComponents == [])
    }
}
