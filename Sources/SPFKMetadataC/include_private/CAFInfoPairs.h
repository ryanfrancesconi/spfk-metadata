// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

#pragma once

#import <Foundation/Foundation.h>

#include <optional>

#include <taglib/tbytevector.h>

/// The strings of a CAF `info` or Apple Loops chunk: a count, then null-terminated UTF-8 key and
/// value pairs.
namespace CAFInfoPairs {

/// Every pair with a value; a repeated key's first. As many as could be read.
NSMutableDictionary<NSString *, NSString *> *read(const TagLib::ByteVector &payload);

/// As `read`, with the pairs whose value is empty.
NSMutableDictionary<NSString *, NSString *> *readAll(const TagLib::ByteVector &payload);

/// `payload` with each of `values` it has a key for set, empty or not; no pair is added or removed.
/// Nil when `payload` cannot be read whole.
std::optional<TagLib::ByteVector> replacing(NSDictionary<NSString *, NSString *> *values,
                                            const TagLib::ByteVector &payload);

/// `payload` with each of `changes` set, an empty value removing its key; every other pair keeps its
/// bytes and place. Empty when no pair is left, and nil when `payload` cannot be read whole.
std::optional<TagLib::ByteVector> applying(NSDictionary<NSString *, NSString *> *changes,
                                           const TagLib::ByteVector &payload);

} // namespace CAFInfoPairs
