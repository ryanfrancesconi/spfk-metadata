// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

#pragma once

#include <optional>
#include <string>
#include <vector>

#include <taglib/tbytevector.h>

/// A Core Audio Format file's chunks, and the replacement of its metadata chunks in place through
/// AudioToolbox.
///
/// Chunks are read and written as raw payloads rather than through Core Audio's typed properties:
/// the marker list property reaches only the first `mark` chunk, and a chunk that grows can move
/// behind the next one of its kind; the info dictionary adds a duration the file does not hold and
/// drops empty values.
namespace CAFChunks {

struct Chunk {
    TagLib::ByteVector id;
    long long size;
    /// Read only for the codes metadata is written to, `desc`, and a `uuid` chunk that is the Apple
    /// Loops one.
    TagLib::ByteVector payload;

    bool isAppleLoop() const;
};

enum class State {
    /// The chunks end exactly at the end of the file.
    Complete,
    /// `data` declares no size, meaning "to the end of the file": a chunk added would become audio.
    Unfinished,
    /// The walk ran past the end of the file or left bytes over, or there is not one `data` chunk.
    Malformed,
    /// Not a CAF, or not readable.
    Unreadable,
};

struct Table {
    State state = State::Unreadable;
    /// Up to where the walk stopped.
    std::vector<Chunk> chunks;

    /// In file order.
    std::vector<TagLib::ByteVector> payloads(const TagLib::ByteVector &id) const;
    /// The first; empty when there is none.
    TagLib::ByteVector payload(const TagLib::ByteVector &id) const;
    /// The Apple Loops chunk after its UUID; empty when there is none.
    TagLib::ByteVector appleLoopStrings() const;
    /// Whether Core Audio writes an Apple Loops payload of `size` bytes where the chunk is now. It
    /// moves one that does not fit to other free space, and Logic Pro imports a MIDI loop whose
    /// strings moved behind its `midi` chunk as audio.
    bool keepsAppleLoopPlace(long long size) const;
    /// From `desc`; 0 when there is none.
    double sampleRate() const;
};

Table read(const char *path);

/// The `uuid` payload of an Apple Loops chunk holding `strings`.
TagLib::ByteVector appleLoopPayload(const TagLib::ByteVector &strings);

struct Edit {
    TagLib::ByteVector id;
    /// The payload of the chunk to change; nil adds a chunk.
    std::optional<TagLib::ByteVector> stored;
    /// Nil removes the chunk.
    std::optional<TagLib::ByteVector> replacement;
    /// The caller's own; not read here.
    unsigned long owner = 0;
    /// Set by `write`: the chunk was read back as asked and the rest of the file is as it was.
    bool written = false;
};

/// The edit that leaves the file's first `id` chunk holding `payload`, or with an empty one the
/// edits that remove every `id` chunk. Nothing when the file already holds that.
void append(std::vector<Edit> &edits, const Table &table, const TagLib::ByteVector &id, const TagLib::ByteVector &payload, unsigned long owner);

/// Makes `edits` to the file `before` was read from, which must be `Complete`, then reads it back.
/// `noErr` proves nothing here: Core Audio reports it for chunks no reader finds again, and for one
/// the disk had no room for, the chunk it replaces gone. False when the file could not be opened for
/// writing or the disk is that full, which leaves it untouched.
bool write(const char *path, const Table &before, std::vector<Edit> &edits);

} // namespace CAFChunks
