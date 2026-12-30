// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

#pragma once

#import <Foundation/Foundation.h>

#import "CAFChunks.h"

/// The records of a CAF's `mark`, `regn` and `strg` chunks. A marker is its 28 stored bytes, a
/// region its header and markers, so that what is not edited is written back as it was.
namespace CAFMarkerContents {

using Record = TagLib::ByteVector;
using Records = std::vector<Record>;

/// `mType` 0, the user's.
extern const TagLib::ByteVector genericType;

TagLib::ByteVector be32(unsigned int value);

// MARK: - Marker records

TagLib::ByteVector markerType(const Record &marker);
double markerFrame(const Record &marker);
unsigned int markerID(const Record &marker);
bool isUserMarker(const Record &marker);

/// With no SMPTE time, on every channel.
Record makeMarker(const TagLib::ByteVector &type, double frame, unsigned int identifier);

Record withMarkerID(const Record &marker, unsigned int identifier);

// MARK: - Region records

unsigned int regionID(const Record &region);
unsigned int regionMarkerCount(const Record &region);
Record regionMarker(const Record &region, unsigned int index);

/// Whose markers are one `rbeg` and one `rend`, in either order.
bool isUserRegion(const Record &region);

/// The frame of the user region's `rbeg` or `rend` marker.
double regionFrame(const Record &region, const char *_Nonnull type);

Record makeRegion(double start, double end, unsigned int identifier);

/// The ID replaced in the header and in each marker that shares it.
Record withRegionID(const Record &region, unsigned int identifier);

/// The user region's flags and IDs over other times.
Record withRegionTimes(const Record &region, double start, double end);

// MARK: - Chunks

/// A `mark` or `regn` chunk.
struct List {
    TagLib::ByteVector stored;

    /// `mSMPTE_TimeType`.
    TagLib::ByteVector timeType = TagLib::ByteVector(4, '\0');

    Records records;

    TagLib::ByteVector render() const;
};

struct Name {
    unsigned int identifier;
    TagLib::ByteVector text;
};

struct Contents {
    std::vector<List> marks;
    std::vector<List> regions;

    /// Each `strg` chunk's.
    std::vector<std::vector<Name>> names;

    /// Nil when no `strg` chunk names it.
    NSString *_Nullable name(unsigned int identifier) const;

    /// Every list's, in file order.
    Records userMarkers() const;

    Records userRegions() const;
};

/// False when any chunk is malformed; `contents` then holds what could be read.
bool parse(const CAFChunks::Table &table, Contents &contents);

/// A `strg` payload; empty for no names.
TagLib::ByteVector render(const std::vector<Name> &names);

} // namespace CAFMarkerContents
