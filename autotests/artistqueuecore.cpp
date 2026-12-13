// SPDX-License-Identifier: LGPL-3.0-or-later
// Portable test for the exact comparison and selection code compiled into Elisa.
#include "../src/artistqueue.h"
#include <cstdio>
#include <string>

struct Samples {
    const std::vector<int> &data;
    ArtistQueue::Format fmt;
    std::size_t offset = 0;
    bool clean = true;
    ArtistQueue::Format format() const { return fmt; }
    int read(int *out, int count)
    {
        const auto n = std::min<std::size_t>(count * 2, data.size() - offset);
        std::copy_n(data.data() + offset, n, out);
        offset += n;
        return static_cast<int>(n / 2);
    }
    bool complete() const { return clean && offset == data.size(); }
};

int main()
{
    using namespace ArtistQueue;
    const auto running = [] { return false; };
    for (int depth : {16, 24}) {
        constexpr int count = 8201;
        Format fmt{count, depth == 16 ? 44100 : 96000, depth};
        std::vector<int> original(count * 2);
        for (std::size_t i = 0; i < original.size(); ++i) {
            original[i] = (static_cast<int>(i) - 8000) * 65536;
        }
        auto mix = original;
        mix.back() ^= 1 << (32 - depth);
        auto compare = [&](Samples a, Samples b) { return identical(a, b, running); };
        if (!compare({original, fmt}, {original, fmt}) || compare({original, fmt}, {mix, fmt})) return 1;
        if (compare({original, fmt}, {original, {count, 48000, depth}})) return 2;
        if (compare({original, fmt}, {original, {count, fmt.rate, 40 - depth}})) return 3;
        auto truncated = original;
        truncated.pop_back();
        if (compare({original, fmt}, {truncated, fmt}) || compare({original, fmt}, {original, fmt, 0, false})) return 4;
        if (compare({original, {count-1,fmt.rate,depth}}, {original, {count-1,fmt.rate,depth}})) return 5;
        const std::vector<std::string> keys{"song","live","song","song","remaster","","song","song"};
        const auto data = [&](std::size_t i) -> Samples { return {i==2 || i==6 ? mix : original, fmt}; };
        const auto selected = keepFirst(keys, [&](auto a, auto b) { return compare(data(a),data(b)); }, running);
        if (selected != std::vector<std::size_t>{0,1,2,4,5}) return 6;
        Samples a{original,fmt}, b{original,fmt};
        if (identical(a,b,[&]{return a.offset>0;}) || a.offset != 8192) return 7;
        if (!keepFirst(keys, [](auto,auto){return false;}, []{return true;}).empty()) return 8;
        std::printf("%d-bit: first copy, final right-channel bit, separate mixes, changed rate/depth, incomplete reads, cancellation OK\n",depth);
    }
}
