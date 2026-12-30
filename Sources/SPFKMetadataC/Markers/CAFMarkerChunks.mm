// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

#include <algorithm>
#include <cmath>
#include <set>

#import "AudioMarker.h"
#import "CAFMarkerChunks.h"
#import "CAFMarkerContents.h"
#import "ChapterMarker.h"

using namespace TagLib;
using namespace CAFMarkerContents;

namespace {

NSString *defaultName(NSUInteger index) { return [NSString stringWithFormat:@"Marker %lu", (unsigned long)index + 1]; }

NSArray *markers(const Contents &contents, double sampleRate) {
    NSMutableArray *result = [NSMutableArray array];

    for (const ByteVector &record : contents.userMarkers()) {
        AudioMarker *marker = [[AudioMarker alloc] init];
        marker.markerID = static_cast<SInt32>(markerID(record));
        marker.time = markerFrame(record) / sampleRate;
        marker.sampleRate = sampleRate;
        marker.name = contents.name(markerID(record)) ?: defaultName(result.count);
        [result addObject:marker];
    }

    return result;
}

NSArray *regions(const Contents &contents, double sampleRate) {
    NSMutableArray *result = [NSMutableArray array];

    for (const ByteVector &record : contents.userRegions()) {
        [result addObject:[[ChapterMarker alloc] initWithName:contents.name(regionID(record)) ?: defaultName(result.count)
                                                    startTime:regionFrame(record, "rbeg") / sampleRate
                                                      endTime:regionFrame(record, "rend") / sampleRate]];
    }

    return result;
}

// MARK: - Comparing

/// Within a thousandth of a frame.
bool isSameTime(NSTimeInterval lhs, NSTimeInterval rhs, double sampleRate) {
    return std::fabs(lhs - rhs) * sampleRate < 1e-3;
}

bool isSameName(NSString *lhs, NSString *rhs) { return [lhs ?: @"" isEqualToString:rhs ?: @""]; }

bool isSameMarkers(NSArray<AudioMarker *> *lhs, NSArray<AudioMarker *> *rhs, double sampleRate) {
    if (lhs.count != rhs.count) return false;

    for (NSUInteger i = 0; i < lhs.count; i++) {
        if (!isSameName(lhs[i].name, rhs[i].name) || !isSameTime(lhs[i].time, rhs[i].time, sampleRate)) return false;
    }

    return true;
}

bool isSameRegions(NSArray<ChapterMarker *> *lhs, NSArray<ChapterMarker *> *rhs, double sampleRate) {
    if (lhs.count != rhs.count) return false;

    for (NSUInteger i = 0; i < lhs.count; i++) {
        if (!isSameName(lhs[i].name, rhs[i].name) || !isSameTime(lhs[i].startTime, rhs[i].startTime, sampleRate) ||
            !isSameTime(lhs[i].endTime, rhs[i].endTime, sampleRate)) return false;
    }

    return true;
}

// MARK: - Building

double framePosition(NSTimeInterval time, double sampleRate) {
    const double frame = std::round(time * sampleRate);
    return frame > 0 ? frame : 0;
}

/// Hands out IDs no kept record or name uses, and collects the names given to them.
struct Identifiers {
    std::set<unsigned int> used;

    /// The replaced records' IDs, given only to one that asks for its own.
    std::set<unsigned int> replaced;

    std::vector<Name> names;

    /// `preferred` when it is free, otherwise the lowest unused ID from 1.
    unsigned int take(SInt64 preferred, NSString *name) {
        unsigned int identifier = 1;

        if (preferred >= 0 && used.count(static_cast<unsigned int>(preferred)) == 0) {
            identifier = static_cast<unsigned int>(preferred);
        } else {
            while (used.count(identifier) > 0 || replaced.count(identifier) > 0) identifier++;
        }

        used.insert(identifier);
        if (name.length > 0) names.push_back({ identifier, ByteVector(name.UTF8String) });

        return identifier;
    }
};

Records buildMarkers(NSArray<AudioMarker *> *markers, const Records &stored, double sampleRate, Identifiers &identifiers) {
    Records records;

    for (AudioMarker *marker in markers) {
        const auto match = std::find_if(stored.begin(), stored.end(), [&](const ByteVector &record) {
            return static_cast<SInt32>(markerID(record)) == marker.markerID && isSameTime(markerFrame(record) / sampleRate, marker.time, sampleRate);
        });

        const unsigned int identifier = identifiers.take(marker.markerID, marker.name);
        records.push_back(match != stored.end() ? withMarkerID(*match, identifier)
                                                : makeMarker(genericType, framePosition(marker.time, sampleRate), identifier));
    }

    return records;
}

Records buildRegions(NSArray<ChapterMarker *> *regions, Records stored, const Contents &contents, double sampleRate,
                     Identifiers &identifiers) {
    Records records;

    for (ChapterMarker *region in regions) {
        const auto isSameRange = [&](const ByteVector &record) {
            return isSameTime(regionFrame(record, "rbeg") / sampleRate, region.startTime, sampleRate) &&
                isSameTime(regionFrame(record, "rend") / sampleRate, region.endTime, sampleRate);
        };

        const double start = framePosition(region.startTime, sampleRate);
        const double end = std::max(start, framePosition(region.endTime, sampleRate));
        auto match = std::find_if(stored.begin(), stored.end(), isSameRange);
        ByteVector record;

        if (match != stored.end()) {
            record = *match;
        } else {
            match = std::find_if(stored.begin(), stored.end(), [&](const ByteVector &candidate) {
                return region.name.length > 0 && isSameName(contents.name(regionID(candidate)), region.name);
            });

            if (match != stored.end()) record = withRegionTimes(*match, start, end);
        }

        const bool isStored = match != stored.end();
        const unsigned int identifier = identifiers.take(isStored ? static_cast<SInt64>(regionID(record)) : -1, region.name);

        if (isStored) {
            records.push_back(withRegionID(record, identifier));
            stored.erase(match);
        } else {
            records.push_back(makeRegion(start, end, identifier));
        }
    }

    return records;
}

/// The edits that put `records` in place of the user's own. They go where the user's are now, else in
/// the file's only list, else in a chunk of their own: a list of another app's alone is never
/// rewritten, since growing one of several can move it behind the next.
void appendListEdits(std::vector<CAFChunks::Edit> &edits, const ByteVector &id, std::vector<List> lists, const Records &records,
                     bool (*isUsers)(const ByteVector &), unsigned long owner) {
    const auto holdsUsers = [&](const List &list) { return std::any_of(list.records.begin(), list.records.end(), isUsers); };
    auto target = std::find_if(lists.begin(), lists.end(), holdsUsers);

    if (target == lists.end() && lists.size() == 1) target = lists.begin();

    for (auto list = lists.begin(); list != lists.end(); ++list) {
        const bool changes = holdsUsers(*list) || (list == target && !records.empty());
        if (!changes) continue;

        list->records.erase(std::remove_if(list->records.begin(), list->records.end(), isUsers), list->records.end());
        if (list == target) list->records.insert(list->records.end(), records.begin(), records.end());

        const std::optional<ByteVector> replacement = list->records.empty() ? std::nullopt : std::optional<ByteVector>(list->render());
        if (replacement != list->stored) edits.push_back({ id, list->stored, replacement, owner });
    }

    if (target == lists.end() && !records.empty()) {
        List list;
        list.records = records;
        edits.push_back({ id, std::nullopt, list.render(), owner });
    }
}

/// The first `strg` chunk's names with those of `replaced` IDs taken out and `names` put in, an ID
/// that stays keeping its place.
ByteVector replacingNames(const std::vector<Name> &stored, const std::set<unsigned int> &replaced, std::vector<Name> names) {
    std::vector<Name> result;

    for (const Name &name : stored) {
        if (replaced.count(name.identifier) == 0) {
            result.push_back(name);
            continue;
        }

        const auto match = std::find_if(names.begin(), names.end(), [&](const Name &candidate) { return candidate.identifier == name.identifier; });

        if (match != names.end()) {
            result.push_back(*match);
            names.erase(match);
        }
    }

    result.insert(result.end(), names.begin(), names.end());
    return CAFMarkerContents::render(result);
}

} // namespace

namespace CAFMarkerChunks {

NSArray *readMarkers(const CAFChunks::Table &table) {
    const double sampleRate = table.sampleRate();
    Contents contents;

    if (sampleRate <= 0) return nil;

    parse(table, contents);
    NSArray *result = markers(contents, sampleRate);
    return result.count > 0 ? result : nil;
}

NSArray *readRegions(const CAFChunks::Table &table) {
    const double sampleRate = table.sampleRate();
    Contents contents;

    if (sampleRate <= 0) return nil;

    parse(table, contents);
    NSArray *result = regions(contents, sampleRate);
    return result.count > 0 ? result : nil;
}

bool appendEdits(std::vector<CAFChunks::Edit> &edits, const CAFChunks::Table &table, NSArray *newMarkers, NSArray *newRegions,
                 unsigned long owner) {
    const double sampleRate = table.sampleRate();
    Contents contents;

    if (sampleRate <= 0) return false;

    const bool whole = parse(table, contents);
    const bool marksChange = !isSameMarkers(markers(contents, sampleRate), newMarkers, sampleRate);
    const bool regionsChange = !isSameRegions(regions(contents, sampleRate), newRegions, sampleRate);

    if (!marksChange && !regionsChange) return true;
    if (!whole) return false;

    Identifiers identifiers;
    std::set<unsigned int> &replaced = identifiers.replaced;

    for (const List &list : contents.marks) {
        for (const ByteVector &record : list.records)
            (marksChange && isUserMarker(record) ? replaced : identifiers.used).insert(markerID(record));
    }

    for (const List &list : contents.regions) {
        for (const ByteVector &record : list.records) {
            const bool isReplaced = regionsChange && isUserRegion(record);
            (isReplaced ? replaced : identifiers.used).insert(regionID(record));

            for (unsigned int i = 0; i < regionMarkerCount(record); i++) {
                const unsigned int identifier = markerID(regionMarker(record, i));
                if (!isReplaced || identifier != regionID(record)) identifiers.used.insert(identifier);
            }
        }
    }

    // An ID a kept record shares is not given up, and neither is one named in a later `strg`.
    for (size_t i = 0; i < contents.names.size(); i++) {
        for (const Name &name : contents.names[i]) {
            if (i > 0 || replaced.count(name.identifier) == 0) identifiers.used.insert(name.identifier);
        }
    }

    for (const unsigned int identifier : identifiers.used)
        replaced.erase(identifier);

    // Regions first: a region has no ID of its own to ask for, only its stored one.
    const Records regionRecords = regionsChange
        ? buildRegions(newRegions, contents.userRegions(), contents, sampleRate, identifiers) : Records();
    const Records markerRecords = marksChange
        ? buildMarkers(newMarkers, contents.userMarkers(), sampleRate, identifiers) : Records();

    // The names first, so no reader finds a marker before its name.
    const std::vector<Name> stored = contents.names.empty() ? std::vector<Name>() : contents.names.front();
    const ByteVector names = replacingNames(stored, replaced, identifiers.names);

    if (!names.isEmpty()) {
        CAFChunks::append(edits, table, "strg", names, owner);
    } else if (!contents.names.empty()) {
        edits.push_back({ "strg", table.payload("strg"), std::nullopt, owner });
    }

    if (marksChange) appendListEdits(edits, "mark", contents.marks, markerRecords, isUserMarker, owner);
    if (regionsChange) appendListEdits(edits, "regn", contents.regions, regionRecords, isUserRegion, owner);

    return true;
}

} // namespace CAFMarkerChunks
