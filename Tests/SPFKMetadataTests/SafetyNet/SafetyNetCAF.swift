// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

import Foundation
import SPFKTesting
import Testing

/// One thing in a CAF's chunks outside its `ID3 ` chunk, which ``SafetyNetID3Item`` reads.
enum SafetyNetCAFItem: Hashable, Sendable, CustomStringConvertible {
    // Owned
    case infoTitle, iXML, markers

    // Foreign
    /// Every `info` pair but the title, in order: those with no tag, with an empty value and in
    /// capitals among them.
    case otherInfo
    /// Each `mark` chunk's typed markers with their names, a line per chunk in file order. Logic Pro
    /// writes its tempo chunk before its sync point chunk, and Core Audio reads only the first.
    case typedMarkers
    /// Every region but those made of one start and one end marker.
    case otherRegions
    /// A whole chunk no writer of ours knows, each copy compared byte for byte.
    case chunk(String)

    var description: String {
        switch self {
        case .infoTitle: "info title"
        case .iXML: "iXML"
        case .markers: "generic markers and start/end regions"
        case .otherInfo: "other info strings"
        case .typedMarkers: "typed markers"
        case .otherRegions: "other regions"
        case let .chunk(id): "chunk \(id)"
        }
    }

    static let ownedItems: [SafetyNetComponent: [SafetyNetItem]] = [
        .tags: [
            .id3(.title), .id3(.customTag), .id3(.otherText), .id3(.frameIDUserText), .id3(.duplicateUserText),
            .caf(.infoTitle),
        ],
        .rating: [.id3(.rating)],
        .artwork: [.id3(.frontCover), .id3(.frontCoverPixels), .id3(.frontCoverPath)],
        .markers: [.caf(.markers)],
        .iXML: [.caf(.iXML)],
        .packet: [.id3(.xmpPacket)],
    ]

    /// Other applications' ID3 frames and CAF chunks, planted by ``SafetyNetCAFPlant``.
    static let foreignItems: [SafetyNetForeignItem] =
        (SafetyNetID3Item.foreignFrames + [.majorVersion]).map { SafetyNetForeignItem(item: .id3($0)) }
            + ([.otherInfo, .typedMarkers, .otherRegions] + SafetyNetCAFPlant.chunkIDs.map(SafetyNetCAFItem.chunk))
            .map { SafetyNetForeignItem(item: .caf($0)) }
}

// MARK: - Reading

extension SafetyNetCAFItem {
    func read(from caf: CAFChunks?) throws -> SafetyNetValue? {
        guard let caf else { return nil }

        func text(_ lines: [String]) -> SafetyNetValue? {
            lines.isEmpty ? nil : .text(lines)
        }

        switch self {
        case .infoTitle:
            return try text(caf.infoStrings().filter { $0.key == "title" }.map(\.value))

        case .otherInfo:
            return try text(caf.infoStrings().filter { $0.key != "title" }.map { "\($0.key): \($0.value)" })

        case .iXML:
            return caf.first("iXML").map { .bytes($0.payload) }

        case .markers:
            let points = try caf.markerLists().joined().filter { $0.type.isEmpty }.map(Self.line)
            let regions = try caf.regions().filter(Self.isUsers).map(Self.line)
            return text(points + regions)

        case .typedMarkers:
            return try text(caf.markerLists().map { $0.filter { !$0.type.isEmpty } }.filter { !$0.isEmpty }.map { list in
                list.map { "\($0.type) \($0.id) \(Self.line($0))" }.joined(separator: ", ")
            })

        case .otherRegions:
            return try text(caf.regions().filter { !Self.isUsers($0) }.map { "\($0.id) flags \($0.flags) \(Self.line($0))" })

        case let .chunk(id):
            let payloads = caf.payloads(id)
            return payloads.isEmpty ? nil : .text(payloads.map { SafetyNetValue.bytes($0).description }.sorted())
        }
    }

    static func line(_ marker: CAFChunks.Marker) -> String {
        "\(Int(marker.frame)) \(marker.name ?? "unnamed")"
    }

    private static func line(_ region: CAFChunks.Region) -> String {
        "\(region.markers.map { "\($0.type) \(Int($0.frame))" }.joined(separator: " ")) \(region.name ?? "unnamed")"
    }

    private static func isUsers(_ region: CAFChunks.Region) -> Bool {
        region.markers.map(\.type).sorted() == ["rbeg", "rend"]
    }
}

// MARK: - Expectations

extension SafetyNetCAFItem {
    func written(by kind: SaveKind, after: SafetyNetSnapshot) throws -> SafetyNetWrite {
        switch self {
        case .infoTitle:
            return .value(.text([SafetyNetEdit.title]))

        case .iXML:
            return .value(.bytes(Data(SafetyNetSetup.iXML.replacingOccurrences(of: SafetyNetSetup.iXMLProject, with: SafetyNetEdit.iXMLProject).utf8)))

        case .markers:
            guard !kind.removesMarkers else { return .value(nil) }
            let sampleRate = try #require(after.caf?.sampleRate)
            return .value(.text(SafetyNetEdit.markers.map { "\(Int(($0.startTime * sampleRate).rounded())) \($0.name ?? "unnamed")" }))

        default:
            return .unchanged
        }
    }
}
