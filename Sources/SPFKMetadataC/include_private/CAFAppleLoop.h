// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

#pragma once

#include <taglib/tbytevector.h>

#include "CAFChunks.h"

/// Replaces a loop's Apple Loops strings, on their own and ahead of the rest of a save, which may
/// then change the same chunks again.
///
/// Logic Pro imports a loop holding a `midi` chunk as audio once its strings have moved behind it, so
/// in such a loop they are written only where they are. Where their space is too small, the `info`,
/// `ID3 ` and `iXML` chunks beside them are moved away first: each is copied elsewhere, the copy
/// read back, and only then the original freed, so the file holds every one of them throughout.
namespace CAFAppleLoop {

enum class Result {
    Written,

    /// The strings could not have stayed in their place. They and every other chunk are as they were.
    Refused,

    /// Tried, and not read back as asked.
    Failed,
};

/// `table` is the file's, which must be `Complete`. It no longer describes the file afterwards.
Result write(const char *path, const CAFChunks::Table &table, const TagLib::ByteVector &strings);

} // namespace CAFAppleLoop
