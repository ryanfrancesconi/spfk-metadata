// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

#include <algorithm>
#include <iterator>

#import "CAFMarkerContents.h"

using namespace TagLib;
using namespace CAFMarkerContents;

namespace {

// mType, mFramePosition, mMarkerID, mSMPTETime, mChannel
const unsigned int markerSize = 28;

// mRegionID, mFlags, mNumberMarkers
const unsigned int regionHeaderSize = 12;

/// False when the list overruns the payload.
bool parseList(const ByteVector &payload, bool regions, List &list) {
    if (payload.size() < 8) return false;

    list.stored = payload;
    list.timeType = payload.mid(0, 4);

    const unsigned int count = payload.toUInt(4, true);
    unsigned int offset = 8;

    for (unsigned int i = 0; i < count; i++) {
        unsigned long long size = markerSize;

        if (regions) {
            if (payload.size() - offset < regionHeaderSize) return false;
            size = regionHeaderSize + static_cast<unsigned long long>(payload.toUInt(offset + 8, true)) * markerSize;
        }

        if (payload.size() - offset < size) return false;

        list.records.push_back(payload.mid(offset, static_cast<unsigned int>(size)));
        offset += static_cast<unsigned int>(size);
    }

    return true;
}

bool parseNames(const ByteVector &payload, std::vector<Name> &names) {
    if (payload.size() < 4) return false;

    const unsigned long long count = payload.toUInt(0, true);
    const unsigned long long strings = 4 + count * 12;
    if (strings > payload.size()) return false;

    for (unsigned int i = 0; i < count; i++) {
        const unsigned int entry = 4 + i * 12;
        const long long start = payload.toLongLong(entry + 4, true);
        if (start < 0 || start >= static_cast<long long>(payload.size() - strings)) return false;

        const unsigned int position = static_cast<unsigned int>(strings + start);
        const int end = payload.find('\0', position);
        if (end < 0) return false;

        names.push_back({ payload.toUInt(entry, true), payload.mid(position, end - position) });
    }

    return true;
}

/// The user's records of every list, in file order.
Records userRecords(const std::vector<List> &lists, bool (*isUsers)(const ByteVector &)) {
    Records records;

    for (const List &list : lists)
        std::copy_if(list.records.begin(), list.records.end(), std::back_inserter(records), isUsers);

    return records;
}

} // namespace

namespace CAFMarkerContents {

// Sized, since a literal of nulls is empty.
const ByteVector genericType(4, '\0');

ByteVector be32(unsigned int value) { return ByteVector::fromUInt(value, true); }

// MARK: - Marker records

ByteVector markerType(const Record &marker) { return marker.mid(0, 4); }
double markerFrame(const Record &marker) { return marker.toFloat64BE(4); }
unsigned int markerID(const Record &marker) { return marker.toUInt(12, true); }
bool isUserMarker(const Record &marker) { return markerType(marker) == genericType; }

Record makeMarker(const ByteVector &type, double frame, unsigned int identifier) {
    return ByteVector(type) + ByteVector::fromFloat64BE(frame) + be32(identifier) + ByteVector(8, '\xFF') + be32(0);
}

Record withMarkerID(const Record &marker, unsigned int identifier) {
    return marker.mid(0, 12) + be32(identifier) + marker.mid(16);
}

// MARK: - Region records

unsigned int regionID(const Record &region) { return region.toUInt(0, true); }
unsigned int regionMarkerCount(const Record &region) { return region.toUInt(8, true); }

Record regionMarker(const Record &region, unsigned int index) {
    return region.mid(regionHeaderSize + index * markerSize, markerSize);
}

bool isUserRegion(const Record &region) {
    if (regionMarkerCount(region) != 2) return false;

    const ByteVector first = markerType(regionMarker(region, 0));
    const ByteVector second = markerType(regionMarker(region, 1));

    return (first == "rbeg" && second == "rend") || (first == "rend" && second == "rbeg");
}

double regionFrame(const Record &region, const char *type) {
    const ByteVector first = regionMarker(region, 0);
    return markerFrame(markerType(first) == type ? first : regionMarker(region, 1));
}

Record makeRegion(double start, double end, unsigned int identifier) {
    return be32(identifier) + be32(0) + be32(2) + makeMarker("rbeg", start, identifier) + makeMarker("rend", end, identifier);
}

Record withRegionID(const Record &region, unsigned int identifier) {
    ByteVector result = be32(identifier) + region.mid(4, regionHeaderSize - 4);

    for (unsigned int i = 0; i < regionMarkerCount(region); i++) {
        const ByteVector marker = regionMarker(region, i);
        result.append(markerID(marker) == regionID(region) ? withMarkerID(marker, identifier) : marker);
    }

    return result;
}

Record withRegionTimes(const Record &region, double start, double end) {
    ByteVector result = region.mid(0, regionHeaderSize);

    for (unsigned int i = 0; i < regionMarkerCount(region); i++) {
        const ByteVector marker = regionMarker(region, i);
        result.append(makeMarker(markerType(marker), markerType(marker) == "rbeg" ? start : end, markerID(marker)));
    }

    return result;
}

// MARK: - Chunks

ByteVector List::render() const {
    ByteVector data = timeType + be32(static_cast<unsigned int>(records.size()));

    for (const Record &record : records)
        data.append(record);

    return data;
}

NSString *Contents::name(unsigned int identifier) const {
    for (const auto &chunk : names) {
        for (const Name &name : chunk) {
            if (name.identifier != identifier) continue;

            return [[NSString alloc] initWithBytes:name.text.data() length:name.text.size() encoding:NSUTF8StringEncoding] ?:
                [[NSString alloc] initWithBytes:name.text.data() length:name.text.size() encoding:NSISOLatin1StringEncoding];
        }
    }

    return nil;
}

Records Contents::userMarkers() const { return userRecords(marks, isUserMarker); }
Records Contents::userRegions() const { return userRecords(regions, isUserRegion); }

bool parse(const CAFChunks::Table &table, Contents &contents) {
    bool whole = true;

    for (const ByteVector &payload : table.payloads("mark")) {
        List list;
        whole = parseList(payload, false, list) && whole;
        contents.marks.push_back(list);
    }

    for (const ByteVector &payload : table.payloads("regn")) {
        List list;
        whole = parseList(payload, true, list) && whole;
        contents.regions.push_back(list);
    }

    for (const ByteVector &payload : table.payloads("strg")) {
        std::vector<Name> names;
        whole = parseNames(payload, names) && whole;
        contents.names.push_back(names);
    }

    return whole;
}

ByteVector render(const std::vector<Name> &names) {
    if (names.empty()) return ByteVector();

    ByteVector entries = be32(static_cast<unsigned int>(names.size()));
    ByteVector strings;

    for (const Name &name : names) {
        entries.append(be32(name.identifier)).append(ByteVector::fromLongLong(strings.size(), true));
        strings.append(name.text).append('\0');
    }

    return entries.append(strings);
}

} // namespace CAFMarkerContents
