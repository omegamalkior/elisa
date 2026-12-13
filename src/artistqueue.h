// SPDX-License-Identifier: LGPL-3.0-or-later
#pragma once

#include <algorithm>
#include <array>
#include <cstddef>
#include <cstdint>
#include <map>
#include <vector>

namespace ArtistQueue
{
struct Format {
    std::int64_t frames;
    int rate;
    int depth;
};

// Readers supply signed, left-aligned int32 stereo frames. Never truncate to 16 bits.
template<class Reader, class Cancel>
bool identical(Reader &a, Reader &b, const Cancel &cancelled)
{
    const auto x = a.format();
    const auto y = b.format();
    if (x.frames <= 0 || x.frames != y.frames || x.rate <= 0 || x.rate != y.rate
        || x.depth != y.depth || (x.depth != 16 && x.depth != 24)) {
        return false;
    }
    constexpr int block = 4096;
    std::array<int, 2 * block> left, right;
    for (auto remaining = x.frames; remaining > 0;) {
        const int n = static_cast<int>(std::min<std::int64_t>(remaining, block));
        if (cancelled() || a.read(left.data(), n) != n || b.read(right.data(), n) != n
            || !std::equal(left.begin(), left.begin() + 2 * n, right.begin())) {
            return false;
        }
        remaining -= n;
    }
    return !cancelled() && a.complete() && b.complete();
}

// The sorted map only locates candidates. Output always follows input order.
// Each distinct recording in a bucket remains eligible for later comparisons.
template<class Key, class Equal, class Cancel>
std::vector<std::size_t> keepFirst(const std::vector<Key> &keys, const Equal &equal, const Cancel &cancelled)
{
    std::map<Key, std::vector<std::size_t>> retained;
    std::vector<std::size_t> keep;
    keep.reserve(keys.size());
    for (std::size_t i = 0; i < keys.size(); ++i) {
        if (cancelled()) {
            return {}; // The caller discards a cancelled request, never a partial queue.
        }
        if (!keys[i].empty()) {
            auto &earlier = retained[keys[i]];
            if (std::any_of(earlier.cbegin(), earlier.cend(), [&](auto j) { return equal(j, i); })) {
                continue;
            }
            earlier.push_back(i);
        }
        keep.push_back(i);
    }
    return keep;
}
}
