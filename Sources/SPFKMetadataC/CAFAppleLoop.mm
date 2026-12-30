// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-metadata

#include <algorithm>
#include <optional>

#import <Foundation/Foundation.h>

#import "CAFAppleLoop.h"

using namespace TagLib;

namespace {

const long long chunkHeaderSize = 12;

/// Where Core Audio puts each chunk of a file as chunks are freed and written.
class Layout {
public:
    struct Item {
        ByteVector id;
        long long size;

        /// In the table; -1 for `free` and for a chunk added since.
        int chunk;
    };

    explicit Layout(const CAFChunks::Table &table) {
        for (size_t i = 0; i < table.chunks.size(); i++) {
            const CAFChunks::Chunk &chunk = table.chunks[i];
            items.push_back({ chunk.id, chunk.size, chunk.id == "free" ? -1 : static_cast<int>(i) });
        }
    }

    /// Takes the smallest `free` chunk that `size` fills exactly or leaves one of a byte or more in,
    /// the first of equals; else the end of the file.
    void add(const ByteVector &id, long long size, int chunk = -1) {
        auto best = items.end();

        for (auto item = items.begin(); item != items.end(); ++item) {
            const bool fits = item->id == "free" && (item->size == size || item->size > size + chunkHeaderSize);
            if (fits && (best == items.end() || item->size < best->size)) best = item;
        }

        if (best == items.end()) {
            items.push_back({ id, size, chunk });
            return;
        }

        const long long rest = best->size - size - chunkHeaderSize;
        *best = { id, size, chunk };
        if (rest > 0) items.insert(best + 1, { "free", rest, -1 });
    }

    /// Merges every `free` chunk with those it touches, anywhere in the file.
    void remove(int chunk) {
        std::vector<Item> merged;

        for (Item &item : items) {
            if (item.chunk == chunk) item = { "free", item.size, -1 };

            if (item.id == "free" && !merged.empty() && merged.back().id == "free") {
                merged.back().size += chunkHeaderSize + item.size;
            } else {
                merged.push_back(item);
            }
        }

        items = merged;
    }

    void replace(int chunk, long long size) {
        const auto item = std::find_if(items.begin(), items.end(), [&](const Item &item) { return item.chunk == chunk; });
        if (item == items.end() || item->size == size) return;

        const ByteVector id = item->id;
        remove(chunk);
        add(id, size, chunk);
    }

    /// The chunks of the table still in the file, but `moved`, in file order.
    std::vector<int> order(const std::vector<int> &moved) const {
        std::vector<int> order;

        for (const Item &item : items) {
            if (item.chunk >= 0 && std::find(moved.begin(), moved.end(), item.chunk) == moved.end()) order.push_back(item.chunk);
        }

        return order;
    }

    /// Which of the chunks with its code `chunk` is, in file order.
    unsigned int index(int chunk) const {
        const auto item = std::find_if(items.begin(), items.end(), [&](const Item &item) { return item.chunk == chunk; });
        if (item == items.end()) return 0;

        return static_cast<unsigned int>(std::count_if(items.begin(), item, [&](const Item &other) { return other.id == item->id; }));
    }

    bool describes(const CAFChunks::Table &table) const {
        return std::equal(items.begin(), items.end(), table.chunks.begin(), table.chunks.end(), [](const Item &item, const CAFChunks::Chunk &chunk) {
            return item.id == chunk.id && item.size == chunk.size;
        });
    }

private:
    std::vector<Item> items;
};

/// Chunks this library writes whole. Not the marker chunks, which hold other applications' markers.
bool isMovable(const CAFChunks::Chunk &chunk) {
    return chunk.id == "info" || chunk.id == "ID3 " || chunk.id == "iXML";
}

/// The movable chunks with nothing but `free` and each other between them and `loop`, nearest first.
std::vector<int> movableChunks(const CAFChunks::Table &table, int loop) {
    std::vector<int> chunks;
    const int count = static_cast<int>(table.chunks.size());

    for (const int step : { -1, 1 }) {
        for (int i = loop + step; i >= 0 && i < count; i += step) {
            if (isMovable(table.chunks[i])) {
                chunks.push_back(i);
            } else if (table.chunks[i].id != "free") {
                break;
            }
        }
    }

    std::stable_sort(chunks.begin(), chunks.end(), [&](int a, int b) { return std::abs(a - loop) < std::abs(b - loop); });

    return chunks;
}

struct Plan {
    std::vector<int> moved;

    /// Once the copies are in the file and the originals still are.
    Layout copied;
};

/// The fewest chunks to move for a `size`-byte payload to stay in place; nil when none would do.
std::optional<Plan> planInPlace(const CAFChunks::Table &table, int loop, long long size) {
    const std::vector<int> movable = movableChunks(table, loop);

    for (size_t count = 0; count <= movable.size(); count++) {
        Plan plan = { { movable.begin(), movable.begin() + count }, Layout(table) };

        for (const int chunk : plan.moved)
            plan.copied.add(table.chunks[chunk].id, table.chunks[chunk].size);

        Layout result = plan.copied;

        for (const int chunk : plan.moved)
            result.remove(chunk);

        result.replace(loop, size);

        if (result.order(plan.moved) == Layout(table).order(plan.moved)) return plan;
    }

    return std::nullopt;
}

bool allWritten(const std::vector<CAFChunks::Edit> &edits) {
    return std::all_of(edits.begin(), edits.end(), [](const CAFChunks::Edit &edit) { return edit.written; });
}

/// Leaves the file with one of each chunk of `plan` again.
void removeCopies(const char *path, const CAFChunks::Table &table, const Plan &plan) {
    const CAFChunks::Table copied = CAFChunks::read(path);
    if (copied.state != CAFChunks::State::Complete) return;

    std::vector<CAFChunks::Edit> removals;

    // Either of the two will do: they hold the same.
    for (const int chunk : plan.moved) {
        const CAFChunks::Chunk &original = table.chunks[chunk];
        if (copied.payloads(original.id).size() > table.payloads(original.id).size())
            removals.push_back({ original.id, original.payload, std::nullopt });
    }

    if (!removals.empty()) CAFChunks::write(path, copied, removals);
}

/// Adds a copy of each chunk to move. False, with none left behind, when the file is not then laid
/// out as planned.
bool writeCopies(const char *path, const CAFChunks::Table &table, const Plan &plan) {
    std::vector<CAFChunks::Edit> copies;

    for (const int chunk : plan.moved)
        copies.push_back({ table.chunks[chunk].id, std::nullopt, table.chunks[chunk].payload });

    if (!CAFChunks::write(path, table, copies)) return false;
    if (allWritten(copies) && plan.copied.describes(CAFChunks::read(path))) return true;

    NSLog(@"CAFAppleLoop: %s was not laid out as expected", path);
    removeCopies(path, table, plan);
    return false;
}

} // namespace

namespace CAFAppleLoop {

Result write(const char *path, const CAFChunks::Table &table, const ByteVector &strings) {
    const auto it = std::find_if(table.chunks.begin(), table.chunks.end(), [](const CAFChunks::Chunk &chunk) { return chunk.isAppleLoop(); });
    if (it == table.chunks.end()) return Result::Refused;

    const int loop = static_cast<int>(it - table.chunks.begin());
    const ByteVector payload = CAFChunks::appleLoopPayload(strings);

    std::vector<CAFChunks::Edit> edits;
    CAFChunks::Table before = table;
    std::optional<Plan> plan;

    if (table.holdsMIDI()) {
        plan = planInPlace(table, loop, payload.size());
        if (!plan) return Result::Refused;

        if (!plan->moved.empty()) {
            if (!writeCopies(path, table, *plan)) return Result::Refused;

            before = CAFChunks::read(path);

            for (const int chunk : plan->moved)
                edits.push_back({ table.chunks[chunk].id, table.chunks[chunk].payload, std::nullopt, 0, plan->copied.index(chunk) });

            // The last first, so that freeing one leaves the index of the next as it is.
            std::sort(edits.begin(), edits.end(), [](const CAFChunks::Edit &a, const CAFChunks::Edit &b) { return a.index > b.index; });
        }
    }

    edits.push_back({ "uuid", it->payload, payload });

    if (!CAFChunks::write(path, before, edits)) {
        if (plan) removeCopies(path, table, *plan);
        return Result::Refused;
    }

    return edits.back().written ? Result::Written : Result::Failed;
}

} // namespace CAFAppleLoop
