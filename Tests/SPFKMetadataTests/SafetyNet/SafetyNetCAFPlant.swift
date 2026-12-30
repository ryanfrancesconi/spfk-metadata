// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

import Foundation
import SPFKTesting

/// What other applications put in a CAF, laid out as Logic Pro lays out an Apple Loop: its overview
/// after `data`, every other chunk ahead of it, and no free space, so whatever grows has to move.
enum SafetyNetCAFPlant {
    enum PlantError: Error {
        case missingChunk(String, URL)
    }

    static let chunkIDs = ["uuid", "midi", "ResU", "ovvw"]

    /// An Apple Loops chunk and one of unknown kind.
    static let chunks: [CAFChunks.Chunk] = [
        CAFChunks.Chunk(id: "uuid", payload: Data([
            0x29, 0x81, 0x92, 0x73, 0xB5, 0xBF, 0x4A, 0xEF, 0xB7, 0x8D, 0x62, 0xD1, 0xEF, 0x90, 0xBB, 0x2C, 0, 0, 0, 1,
        ]) + Data("beat count\u{0}8\u{0}".utf8)),
        CAFChunks.Chunk(id: "uuid", payload: Data([UInt8](repeating: 0xA5, count: 33))),
        CAFChunks.Chunk(id: "midi", payload: Data("MThd".utf8) + Data([0, 0, 0, 6, 0, 1, 0, 1, 0, 96])),
        CAFChunks.Chunk(id: "ResU", payload: Data([0x53, 0x4E, 0x00, 0xFF, 0x01])),
    ]

    static let infoPairs = [("approximate duration in seconds", "4.394"), ("Safety Net Key", "Kept"), ("subtitle", "")]

    /// An album in `info` alone, which the setup save takes into the ID3 tag as text it does not edit.
    static func addAlbum(to url: URL) throws {
        try CAFChunkBuilder.rewrite(url) { chunks in
            let info = try CAFChunks(contentsOf: url).infoStrings().map { ($0.key, $0.value) }
            chunks.removeAll { $0.id == "info" }
            chunks.insert(CAFChunkBuilder.info(info + [("album", "Safety Net Album")]), at: 1)
        }
    }

    /// Re-renders the setup save's `ID3 ` chunk as ID3v2.3 with the foreign frames planted, adds
    /// `info` pairs, chunks, and Logic's two typed marker chunks and a sustain loop around the
    /// setup's own markers, with a region of the user's.
    static func plant(in url: URL) throws {
        try CAFChunkBuilder.rewrite(url) { chunks in
            let caf = try CAFChunks(contentsOf: url)

            func require(_ id: String) throws -> CAFChunks.Chunk {
                guard let chunk = caf.first(id) else { throw PlantError.missingChunk(id, url) }
                return chunk
            }

            guard let tag = try ID3v2Frames.tag(in: require("ID3 ").payload) else { throw PlantError.missingChunk("ID3 ", url) }
            let frames = try SafetyNetID3Plant.plantedFrames(from: tag.frames, majorVersion: tag.majorVersion)
            let info = try caf.infoStrings().map { ($0.key, $0.value) }
            let names = try caf.names().sorted { $0.key < $1.key }.map { ($0.key, $0.value) }

            typealias Builder = CAFChunkBuilder
            let audio = try require("data")
            let loop = Builder.region(id: 90, flags: 3, markers: [
                Builder.marker(type: "slbg", frame: 100, id: 91), Builder.marker(type: "slen", frame: 900, id: 92),
            ])

            let region = Builder.region(id: 95, flags: 0, markers: [
                Builder.marker(type: "rbeg", frame: 2000, id: 96), Builder.marker(type: "rend", frame: 4000, id: 97),
            ])

            chunks.removeAll { ["free", "data", "info", "ID3 ", "strg"].contains($0.id) }
            chunks += Self.chunks + [
                Builder.info(info + infoPairs),
                CAFChunks.Chunk(id: "ID3 ", payload: ID3v24TagBuilder.version3Tag(frames: frames)),
                Builder.markers([Builder.marker(type: "tmpo", frame: 0, id: 80), Builder.marker(type: "tmpo", frame: 2000, id: 81)]),
                Builder.markers([Builder.marker(type: "rsyc", frame: 0, id: 0)], timeType: 2),
                Builder.regions([loop]),
                Builder.regions([region]),
                Builder.names(names + [(80, "110.0"), (81, "120.0"), (90, "Loop"), (95, "Setup Region")]),
                audio,
                CAFChunks.Chunk(id: "ovvw", payload: Data([UInt8](repeating: 0xF3, count: 264))),
            ]
        }
    }
}
