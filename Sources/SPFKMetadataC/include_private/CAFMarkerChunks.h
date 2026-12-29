// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

#pragma once

#import <Foundation/Foundation.h>

#import "CAFChunks.h"

/// The user's markers and regions in a CAF's `mark` and `regn` chunks, their names in `strg`.
///
/// A point marker of type generic is the user's, and so is a region made of one `rbeg` and one
/// `rend` marker. Any other belongs to the app that wrote it: never read here, always kept. A name
/// is found by ID alone, so markers and regions share one set of IDs.
namespace CAFMarkerChunks {

/// `AudioMarker`s from every `mark` chunk, in file order. Nil when there are none.
NSArray *_Nullable readMarkers(const CAFChunks::Table &table);

/// `ChapterMarker`s from every `regn` chunk, in file order. Nil when there are none.
NSArray *_Nullable readRegions(const CAFChunks::Table &table);

/// The edits that replace the user's markers with `markers` and regions with `regions`, none for
/// what the file already holds. A marker keeping its ID and time, and a region keeping its times or
/// its name, keeps the rest of its record. False when a chunk cannot be read or there is no sample rate.
bool appendEdits(std::vector<CAFChunks::Edit> &edits, const CAFChunks::Table &table, NSArray *_Nonnull markers,
                 NSArray *_Nonnull regions, unsigned long owner);

} // namespace CAFMarkerChunks
