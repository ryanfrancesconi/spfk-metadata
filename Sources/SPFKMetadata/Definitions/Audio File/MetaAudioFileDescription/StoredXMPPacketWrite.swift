// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

import Foundation
import SPFKAudioBase
import SPFKBase
import SPFKMetadataBase
internal import SPFKMetadataC

/// What a native save does with the XMP packet a WAV's `_PMX` chunk, or an MP3's or CAF's
/// ID3v2 `PRIV` frame, stores. The bytes are written as given; nothing here parses XMP.
public enum StoredXMPPacketWrite: Sendable, Hashable {
    case keep
    case replace(String)
    case remove

    /// The formats whose packet is stored beside the native metadata, without the XMP toolkit.
    public static let fileTypes: Set<AudioFileType> = [.wav, .mp3, .caf]

    /// The packet the file stores, as written: unlike a toolkit read, no native metadata is
    /// merged in. `nil` when there is none, or for a format outside ``fileTypes``.
    public static func storedPacket(in url: URL) -> String? {
        if let packet = TagLibBridge.storedXMPPacket(url.path) { return packet }

        guard AudioFileType(url: url) == .caf else { return nil }

        let cafFile = CAFFileC(path: url.path)
        return cafFile.loadTags() ? cafFile.xmpPacket : nil
    }

    /// Writes the packet alone, leaving every native chunk as it is on disk. Nothing for ``keep``.
    func write(to url: URL) throws {
        var packet: String?
        var needsWrite = false
        apply { packet = $0; needsWrite = true }

        guard needsWrite else { return }

        if AudioFileType(url: url) == .caf {
            let cafFile = CAFFileC.componentWriter(path: url.path)
            cafFile.xmpNeedsSave = true
            cafFile.xmpPacket = packet
            try cafFile.save(orThrow: .writeFailed(.xmp, url))
            return
        }

        guard TagLibBridge.setStoredXMPPacket(packet, path: url.path) else {
            throw MetadataError.writeFailed(.xmp, url)
        }
    }

    /// Calls `body` with the packet to store, `nil` to remove it; not at all for ``keep``.
    func apply(_ body: (String?) -> Void) {
        switch self {
        case .keep: break
        case let .replace(packet): body(packet)
        case .remove: body(nil)
        }
    }
}
