// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

import Foundation
import SPFKTesting
import Testing

/// One thing in a CAF's chunks outside its `ID3 ` chunk, which ``SafetyNetID3Item`` reads.
enum SafetyNetCAFItem: Hashable, Sendable, CustomStringConvertible {
    // Owned
    case infoTitle, bextDescription, bextOriginator, markers

    /// Every iXML element with its value but the BEXT's, sorted.
    case iXML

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

    /// The place of every chunk no writer of ours writes, `data` included. Logic Pro imports a MIDI
    /// loop as audio once its chunks change order.
    case chunkOrder

    var description: String {
        switch self {
        case .infoTitle: "info title"
        case .iXML: "iXML outside BEXT"
        case .bextDescription: "iXML BEXT description"
        case .bextOriginator: "iXML BEXT originator"
        case .markers: "generic markers and start/end regions"
        case .otherInfo: "other info strings"
        case .typedMarkers: "typed markers"
        case .otherRegions: "other regions"
        case let .chunk(id): "chunk \(id)"
        case .chunkOrder: "order of other chunks"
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
        .bext: [.caf(.bextDescription), .caf(.bextOriginator)],
        .iXML: [.caf(.iXML)],
        .packet: [.id3(.xmpPacket)],
    ]

    /// Other applications' ID3 frames and CAF chunks, planted by ``SafetyNetCAFPlant``.
    static let foreignItems: [SafetyNetForeignItem] =
        (SafetyNetID3Item.foreignFrames + [.majorVersion]).map { SafetyNetForeignItem(item: .id3($0)) }
            + ([.otherInfo, .typedMarkers, .otherRegions, .chunkOrder] + SafetyNetCAFPlant.chunkIDs.map(SafetyNetCAFItem.chunk))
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
            return try text(Self.iXMLLines(caf.first("iXML")?.payload).filter { !$0.hasPrefix(Self.bextPath) })

        case .bextDescription:
            return try text(Self.iXMLLines(caf.first("iXML")?.payload).filter { $0.hasPrefix("\(Self.bextPath)/BWF_DESCRIPTION:") })

        case .bextOriginator:
            return try text(Self.iXMLLines(caf.first("iXML")?.payload).filter { $0.hasPrefix("\(Self.bextPath)/BWF_ORIGINATOR:") })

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

        case .chunkOrder:
            let written = ["free", "info", "ID3 ", "iXML", "mark", "strg", "regn"]
            return text(caf.chunks.filter { !written.contains($0.id) }.map { "\($0.id) of \($0.payload.count) bytes" })
        }
    }

    private static let bextPath = "BWFXML/BEXT"

    /// A line per element without children, its path and text, read by Foundation's parser.
    private static func iXMLLines(_ payload: Data?) throws -> [String] {
        guard let payload else { return [] }

        let leaves = XMLLeafLines()
        let parser = XMLParser(data: payload)
        parser.delegate = leaves
        guard parser.parse() else { throw parser.parserError ?? CocoaError(.fileReadCorruptFile) }
        return leaves.lines.sorted()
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
            let edited = SafetyNetSetup.iXML.replacingOccurrences(of: SafetyNetSetup.iXMLProject, with: SafetyNetEdit.iXMLProject)
            return try .value(.text(Self.iXMLLines(Data(edited.utf8))))

        case .bextDescription:
            return .value(.text(["\(Self.bextPath)/BWF_DESCRIPTION: \(SafetyNetEdit.bextSequenceDescription)"]))

        case .markers:
            guard !kind.removesMarkers else { return .value(nil) }
            let sampleRate = try #require(after.caf?.sampleRate)
            return .value(.text(SafetyNetEdit.markers.map { "\(Int(($0.startTime * sampleRate).rounded())) \($0.name ?? "unnamed")" }))

        default:
            return .unchanged
        }
    }
}

/// `XMLDocument` is macOS only.
private final class XMLLeafLines: NSObject, XMLParserDelegate {
    private(set) var lines: [String] = []
    private var path: [String] = []
    private var text = ""
    private var isLeaf = false

    func parser(
        _: XMLParser, didStartElement name: String, namespaceURI _: String?, qualifiedName _: String?,
        attributes _: [String: String]
    ) {
        path.append(name)
        text = ""
        isLeaf = true
    }

    func parser(_: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_: XMLParser, foundCDATA block: Data) {
        text += String(decoding: block, as: UTF8.self)
    }

    func parser(_: XMLParser, didEndElement _: String, namespaceURI _: String?, qualifiedName _: String?) {
        if isLeaf { lines.append("\(path.joined(separator: "/")): \(text)") }
        path.removeLast()
        isLeaf = false
    }
}
