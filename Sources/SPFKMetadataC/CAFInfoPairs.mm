// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

#include <utility>
#include <vector>

#import "CAFInfoPairs.h"

using namespace TagLib;

namespace {

using Pairs = std::vector<std::pair<ByteVector, ByteVector>>;

/// False when the pairs do not fill the payload exactly; `pairs` then holds those before the fault.
bool parse(const ByteVector &payload, Pairs &pairs) {
    if (payload.isEmpty()) return true;
    if (payload.size() < 4) return false;

    const unsigned int count = payload.toUInt(0, true);
    unsigned int offset = 4;

    for (unsigned int i = 0; i < count; i++) {
        const int keyEnd = payload.find('\0', offset);
        const int valueEnd = keyEnd < 0 ? -1 : payload.find('\0', keyEnd + 1);
        if (valueEnd < 0) return false;

        pairs.emplace_back(payload.mid(offset, keyEnd - offset), payload.mid(keyEnd + 1, valueEnd - keyEnd - 1));
        offset = valueEnd + 1;
    }

    return offset == payload.size();
}

/// Latin-1 when the bytes are not UTF-8.
NSString *string(const ByteVector &bytes) {
    return [[NSString alloc] initWithBytes:bytes.data() length:bytes.size() encoding:NSUTF8StringEncoding] ?:
        [[NSString alloc] initWithBytes:bytes.data() length:bytes.size() encoding:NSISOLatin1StringEncoding];
}

NSMutableDictionary<NSString *, NSString *> *dictionary(const ByteVector &payload, bool keepingEmpty) {
    Pairs pairs;
    parse(payload, pairs);

    NSMutableDictionary *dictionary = [NSMutableDictionary dictionary];

    for (const auto &[key, value] : pairs) {
        NSString *name = string(key);
        if ((keepingEmpty || !value.isEmpty()) && !dictionary[name]) dictionary[name] = string(value);
    }

    return dictionary;
}

} // namespace

namespace CAFInfoPairs {

NSMutableDictionary<NSString *, NSString *> *read(const ByteVector &payload) {
    return dictionary(payload, false);
}

NSMutableDictionary<NSString *, NSString *> *readAll(const ByteVector &payload) {
    return dictionary(payload, true);
}

std::optional<ByteVector> replacing(NSDictionary<NSString *, NSString *> *values, const ByteVector &payload) {
    Pairs pairs;
    if (!parse(payload, pairs)) return std::nullopt;
    if (pairs.empty()) return payload;

    ByteVector replaced = payload.mid(0, 4);

    for (const auto &[key, stored] : pairs) {
        NSString *value = values[string(key)];
        const bool isStored = !value || [value isEqualToString:string(stored)];
        replaced.append(key).append('\0').append(isStored ? stored : ByteVector(value.UTF8String)).append('\0');
    }

    return replaced;
}

std::optional<ByteVector> applying(NSDictionary<NSString *, NSString *> *changes, const ByteVector &payload) {
    Pairs pairs;
    if (!parse(payload, pairs)) return std::nullopt;

    NSMutableDictionary<NSString *, NSString *> *remaining = [changes mutableCopy];
    NSDictionary<NSString *, NSString *> *stored = read(payload);
    ByteVector body;
    unsigned int count = 0;

    const auto appendPair = [&](const ByteVector &key, const ByteVector &value) {
        body.append(key).append('\0').append(value).append('\0');
        count++;
    };

    for (const auto &[key, value] : pairs) {
        NSString *name = string(key);
        NSString *change = changes[name];

        if (!change || (change.length > 0 && [stored[name] isEqualToString:change])) {
            appendPair(key, value);
        } else if (NSString *replacement = remaining[name]; replacement.length > 0) {
            appendPair(key, ByteVector(replacement.UTF8String));
        }

        [remaining removeObjectForKey:name];
    }

    // Sorted, so the same tags always give the same bytes.
    for (NSString *name in [remaining.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        if (name.length > 0 && remaining[name].length > 0) appendPair(ByteVector(name.UTF8String), ByteVector(remaining[name].UTF8String));
    }

    if (count == 0 && pairs.empty()) return payload;

    return count > 0 ? ByteVector::fromUInt(count, true).append(body) : ByteVector();
}

} // namespace CAFInfoPairs
