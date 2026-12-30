// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

import AVFoundation
import Foundation
import SPFKTesting

/// Rewrites a CAF's chunk list, for planting what another application would have written. Chunks
/// the edit leaves alone keep their bytes and order.
enum CAFChunkBuilder {
    typealias Chunk = CAFChunks.Chunk

    /// Reads the file's chunks, hands them to `edit`, and writes the result.
    static func rewrite(_ url: URL, _ edit: (inout [Chunk]) throws -> Void) throws {
        var chunks = try CAFChunks(contentsOf: url).chunks
        try edit(&chunks)
        try encode(chunks).write(to: url)
    }

    /// A whole file: version 1, no flags, then each chunk as its code, big-endian size and payload.
    static func encode(_ chunks: [Chunk]) -> Data {
        chunks.reduce(into: Data("caff".utf8) + be(UInt16(1)) + be(UInt16(0))) { data, chunk in
            data += Data(chunk.id.utf8) + be(Int64(chunk.payload.count)) + chunk.payload
        }
    }

    static func be(_ value: some FixedWidthInteger) -> Data {
        withUnsafeBytes(of: value.bigEndian) { Data($0) }
    }

    static func info(_ pairs: [(String, String)]) -> Chunk {
        Chunk(id: "info", payload: strings(pairs))
    }

    /// The Apple Loops chunk.
    static func appleLoop(_ pairs: [(String, String)]) -> Chunk {
        let id = Data([0x29, 0x81, 0x92, 0x73, 0xB5, 0xBF, 0x4A, 0xEF, 0xB7, 0x8D, 0x62, 0xD1, 0xEF, 0x90, 0xBB, 0x2C])
        return Chunk(id: "uuid", payload: id + strings(pairs))
    }

    private static func strings(_ pairs: [(String, String)]) -> Data {
        be(UInt32(pairs.count)) + pairs.reduce(into: Data()) { $0 += Data($1.0.utf8) + [0] + Data($1.1.utf8) + [0] }
    }

    /// `type` is a four-character code, or empty for a generic marker.
    static func marker(type: String, frame: Double, id: UInt32) -> Data {
        (type.isEmpty ? be(UInt32(0)) : Data(type.utf8)) + be(frame.bitPattern) + be(id) + Data(repeating: 0xFF, count: 8) + be(UInt32(0))
    }

    static func markers(_ markers: [Data], timeType: UInt32 = 0) -> Chunk {
        Chunk(id: "mark", payload: be(timeType) + be(UInt32(markers.count)) + markers.reduce(Data(), +))
    }

    static func region(id: UInt32, flags: UInt32, markers: [Data]) -> Data {
        be(id) + be(flags) + be(UInt32(markers.count)) + markers.reduce(Data(), +)
    }

    static func regions(_ regions: [Data]) -> Chunk {
        Chunk(id: "regn", payload: be(UInt32(0)) + be(UInt32(regions.count)) + regions.reduce(Data(), +))
    }

    static func names(_ names: [(UInt32, String)]) -> Chunk {
        var entries = be(UInt32(names.count))
        var strings = Data()

        for (id, name) in names {
            entries += be(id) + be(Int64(strings.count))
            strings += Data(name.utf8) + [0]
        }

        return Chunk(id: "strg", payload: entries + strings)
    }

    /// Re-encodes the file's audio as AAC, whose `pakt` and `kuki` chunks PCM lacks, in place.
    static func convertToAAC(_ url: URL) throws {
        let source = url.deletingPathExtension().appendingPathExtension("source.caf")
        try FileManager.default.moveItem(at: url, to: source)
        defer { try? FileManager.default.removeItem(at: source) }

        let input = try AVAudioFile(forReading: source)
        let format = input.processingFormat
        let output = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: format.sampleRate, AVNumberOfChannelsKey: format.channelCount,
        ])

        let frames = AVAudioFrameCount(input.length)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { throw CocoaError(.fileReadUnknown) }
        try input.read(into: buffer, frameCount: min(frames, AVAudioFrameCount(format.sampleRate)))
        try output.write(from: buffer)
    }
}
