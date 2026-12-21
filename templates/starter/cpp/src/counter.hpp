// Counter: a number that Z and C change, and a question before Enter resets it.
#pragma once

#include <qubix.hpp>

#include <cstdint>
#include <optional>

struct Counter {
    uint16_t value = 7;
    // The reset question while it is open. It takes every key until it is answered.
    std::optional<qubix::Confirmation> question;

    qubix::Action handle_key(const qubix::Key &key);
    qubix::Screen view(qubix::Builder &b) const;
};
