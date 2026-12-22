// The count and its rules. It draws nothing and knows no keys, so its tests need no screen.
#pragma once

#include <cstdint>

struct Count {
    uint16_t value = 7;

    // One less, down to 0.
    void less() {
        if (value > 0) value--;
    }

    // One more, up to 65535, the most that a uint16_t holds.
    void more() {
        if (value < UINT16_MAX) value++;
    }

    void reset() { value = 0; }
};
