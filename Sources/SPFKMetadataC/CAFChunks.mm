// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

#include <algorithm>
#include <cstdio>
#include <map>
#include <memory>
#include <sys/mount.h>
#include <sys/param.h>

#import <AudioToolbox/AudioToolbox.h>
#import <Foundation/Foundation.h>

#import "CAFChunks.h"

using namespace TagLib;

namespace {
const long long fileHeaderSize = 8;
const long long chunkHeaderSize = 12;

const std::vector<ByteVector> &payloadIDs() {
    static const std::vector<ByteVector> ids = { "desc", "info", "ID3 ", "iXML", "mark", "regn", "strg" };
    return ids;
}

/// 29819273-B5BF-4AEF-B78D-62D1EF90BB2C, as Logic Pro and GarageBand write it.
const ByteVector &appleLoopID() {
    static const ByteVector id("\x29\x81\x92\x73\xb5\xbf\x4a\xef\xb7\x8d\x62\xd1\xef\x90\xbb\x2c", 16);
    return id;
}

bool contains(const std::vector<ByteVector> &ids, const ByteVector &id) {
    return std::find(ids.begin(), ids.end(), id) != ids.end();
}

ByteVector readBytes(FILE *file, long long offset, size_t count) {
    ByteVector bytes(static_cast<unsigned int>(count), '\0');

    if (fseeko(file, offset, SEEK_SET) != 0) return ByteVector();

    bytes.resize(static_cast<unsigned int>(fread(bytes.data(), 1, count, file)));
    return bytes;
}

AudioFileID openAudioFile(const char *path, AudioFilePermissions permission) {
    NSURL *url = [NSURL fileURLWithFileSystemRepresentation:path isDirectory:NO relativeToURL:nil];
    AudioFileID file = nullptr;
    const OSStatus status = AudioFileOpenURL((__bridge CFURLRef)url, permission, kAudioFileCAFType, &file);

    if (status != noErr) {
        NSLog(@"CAFChunks: Failed to open %s (%d)", path, (int)status);
        return nullptr;
    }

    return file;
}

/// -1 when Core Audio cannot say.
SInt64 packetCount(const char *path) {
    AudioFileID file = openAudioFile(path, kAudioFileReadPermission);
    if (!file) return -1;

    UInt64 packets = 0;
    UInt32 size = sizeof(packets);
    const OSStatus status = AudioFileGetProperty(file, kAudioFilePropertyAudioDataPacketCount, &size, &packets);
    AudioFileClose(file);

    return status == noErr ? static_cast<SInt64>(packets) : -1;
}

UInt32 chunkCount(AudioFileID file, UInt32 code) {
    UInt32 count = 0;
    return AudioFileCountUserData(file, code, &count) == noErr ? count : 0;
}

/// The index of the `code` chunk holding `payload`, looked up for each edit because an earlier one
/// can reorder the chunks. -1 when there is none.
SInt64 indexOfChunk(AudioFileID file, UInt32 code, const ByteVector &payload) {
    const UInt32 count = chunkCount(file, code);

    for (UInt32 i = 0; i < count; i++) {
        UInt32 size = 0;
        if (AudioFileGetUserDataSize(file, code, i, &size) != noErr || size != payload.size()) continue;

        ByteVector stored(size, '\0');
        if (AudioFileGetUserData(file, code, i, &size, stored.data()) == noErr && stored == payload) return i;
    }

    return -1;
}

bool apply(AudioFileID file, const CAFChunks::Edit &edit) {
    const UInt32 code = edit.id.toUInt(0, true);
    SInt64 index = chunkCount(file, code);

    if (edit.stored) {
        index = indexOfChunk(file, code, *edit.stored);
        if (index < 0) return false;
    }

    const OSStatus status = edit.replacement
        ? AudioFileSetUserData(file, code, static_cast<UInt32>(index), edit.replacement->size(), edit.replacement->data())
        : AudioFileRemoveUserData(file, code, static_cast<UInt32>(index));

    if (status != noErr) NSLog(@"CAFChunks: Failed to write %s (%d)", edit.id.toHex().data(), (int)status);

    return status == noErr;
}

/// In file order, each chunk outside `ids`, `data` included, and each within them whose payload is not
/// read, as its code and size. Core Audio reuses `free`, so it is no part of it. The Apple Loops chunk
/// has a place even when `ids` covers it, stated without its size, which an edit changes.
std::vector<std::pair<ByteVector, long long>> otherChunks(const CAFChunks::Table &table, const std::vector<ByteVector> &ids) {
    std::vector<std::pair<ByteVector, long long>> others;

    for (const CAFChunks::Chunk &chunk : table.chunks) {
        if (chunk.id == "free") continue;

        const bool compared = contains(ids, chunk.id) && chunk.payload.size() == chunk.size;

        if (!compared) {
            others.emplace_back(chunk.id, chunk.size);
        } else if (chunk.isAppleLoop()) {
            others.emplace_back(chunk.id, -1);
        }
    }

    return others;
}

/// Whether the disk can hold every chunk `edits` writes, were each to go at the end of the file.
bool hasRoom(const char *path, const std::vector<CAFChunks::Edit> &edits) {
    struct statfs disk;
    if (statfs(path, &disk) != 0 || disk.f_blocks == 0) return true;

    unsigned long long size = 0;
    for (const CAFChunks::Edit &edit : edits) {
        if (edit.replacement) size += chunkHeaderSize + edit.replacement->size();
    }

    return size <= disk.f_bavail * disk.f_bsize;
}

std::vector<ByteVector> sorted(std::vector<ByteVector> payloads) {
    std::sort(payloads.begin(), payloads.end());
    return payloads;
}
} // namespace

namespace CAFChunks {
bool Chunk::isAppleLoop() const {
    return id == "uuid" && payload.startsWith(appleLoopID());
}

std::vector<ByteVector> Table::payloads(const ByteVector &id) const {
    std::vector<ByteVector> payloads;

    for (const Chunk &chunk : chunks) {
        if (chunk.id == id) payloads.push_back(chunk.payload);
    }

    return payloads;
}

ByteVector Table::payload(const ByteVector &id) const {
    const std::vector<ByteVector> all = payloads(id);
    return all.empty() ? ByteVector() : all.front();
}

ByteVector Table::appleLoopStrings() const {
    for (const Chunk &chunk : chunks) {
        if (chunk.isAppleLoop()) return chunk.payload.mid(appleLoopID().size());
    }

    return ByteVector();
}

bool Table::keepsAppleLoopPlace(long long size) const {
    const auto loop = std::find_if(chunks.begin(), chunks.end(), [](const Chunk &chunk) { return chunk.isAppleLoop(); });
    if (loop == chunks.end()) return false;
    if (size == loop->size) return true;

    // Core Audio frees the chunk, merges free chunks that touch, and takes the smallest space that
    // `size` fills exactly or leaves a `free` chunk of a byte or more in; the first of equals.
    long long smallest = 0;
    bool isLoopSpace = false;

    for (auto chunk = chunks.begin(); chunk != chunks.end();) {
        long long space = -chunkHeaderSize;
        bool holdsLoop = false;

        for (; chunk != chunks.end() && (chunk == loop || chunk->id == "free"); ++chunk) {
            space += chunkHeaderSize + chunk->size;
            holdsLoop = holdsLoop || chunk == loop;
        }

        if ((space == size || space > size + chunkHeaderSize) && (smallest == 0 || space < smallest)) {
            smallest = space;
            isLoopSpace = holdsLoop;
        }

        if (chunk != chunks.end()) ++chunk;
    }

    return isLoopSpace;
}

double Table::sampleRate() const {
    const ByteVector description = payload("desc");
    return description.size() >= 8 ? description.toFloat64BE(0) : 0;
}

Table read(const char *path) {
    Table table;
    const std::unique_ptr<FILE, int (*)(FILE *)> handle(fopen(path, "rb"), fclose);
    FILE *file = handle.get();

    if (!file || fseeko(file, 0, SEEK_END) != 0) return table;

    const long long length = ftello(file);

    if (length < fileHeaderSize || !readBytes(file, 0, fileHeaderSize).startsWith("caff")) return table;

    table.state = State::Malformed;
    long long offset = fileHeaderSize;
    int dataChunks = 0;

    while (offset < length) {
        const ByteVector header = readBytes(file, offset, chunkHeaderSize);
        if (header.size() < chunkHeaderSize) return table;

        Chunk chunk = { header.mid(0, 4), header.toLongLong(4u, true), ByteVector() };

        if (chunk.id == "data") {
            dataChunks++;

            if (chunk.size == -1) {
                table.state = State::Unfinished;
                return table;
            }
        }

        if (chunk.size < 0 || chunk.size > length - offset - chunkHeaderSize) return table;

        const bool isAppleLoop = chunk.id == "uuid" && chunk.size >= appleLoopID().size() &&
            readBytes(file, offset + chunkHeaderSize, appleLoopID().size()) == appleLoopID();

        if (isAppleLoop || contains(payloadIDs(), chunk.id)) {
            // Past what one Core Audio call can write, or TagLib can hold.
            if (chunk.size > INT32_MAX) return table;

            chunk.payload = readBytes(file, offset + chunkHeaderSize, static_cast<size_t>(chunk.size));
            if (chunk.payload.size() != chunk.size) return table;
        }

        offset += chunkHeaderSize + chunk.size;
        table.chunks.push_back(chunk);
    }

    if (dataChunks == 1) table.state = State::Complete;

    return table;
}

ByteVector appleLoopPayload(const ByteVector &strings) {
    return ByteVector(appleLoopID()).append(strings);
}

void append(std::vector<Edit> &edits, const Table &table, const ByteVector &id, const ByteVector &payload, unsigned long owner) {
    const std::vector<ByteVector> stored = table.payloads(id);

    if (payload.isEmpty()) {
        for (const ByteVector &chunk : stored)
            edits.push_back({ id, chunk, std::nullopt, owner });
    } else if (stored.empty()) {
        edits.push_back({ id, std::nullopt, payload, owner });
    } else if (stored.front() != payload) {
        edits.push_back({ id, stored.front(), payload, owner });
    }
}

bool write(const char *path, const Table &before, std::vector<Edit> &edits) {
    if (!hasRoom(path, edits)) {
        NSLog(@"CAFChunks: No room on the disk to write %s", path);
        return false;
    }

    const SInt64 packets = packetCount(path);
    AudioFileID file = openAudioFile(path, kAudioFileReadWritePermission);

    if (!file) return false;

    std::vector<ByteVector> ids;
    std::map<ByteVector, std::vector<ByteVector>> expected;

    for (const Edit &edit : edits) {
        if (!contains(ids, edit.id)) {
            ids.push_back(edit.id);
            expected[edit.id] = before.payloads(edit.id);
        }

        std::vector<ByteVector> &payloads = expected[edit.id];

        if (edit.stored) {
            if (const auto it = std::find(payloads.begin(), payloads.end(), *edit.stored); it != payloads.end()) payloads.erase(it);
        }

        if (edit.replacement) payloads.push_back(*edit.replacement);

        apply(file, edit);
    }

    const bool closed = AudioFileClose(file) == noErr;
    const Table after = read(path);
    const bool intact = closed && after.state == State::Complete && otherChunks(after, ids) == otherChunks(before, ids) &&
        packetCount(path) == packets;

    if (!intact) NSLog(@"CAFChunks: %s did not read back as it was before the write", path);

    for (Edit &edit : edits)
        edit.written = intact && sorted(after.payloads(edit.id)) == sorted(expected[edit.id]);

    return true;
}
} // namespace CAFChunks
