// The Counter screen: a count that Z and C change, and a question before Enter resets it.
#pragma once

#include "model/count.hpp"

#include <qubix.hpp>

#include <optional>

struct Counter {
    Count count;
    // The reset question while it is open. It takes every key until it is answered.
    std::optional<qubix::Confirmation> question;

    qubix::Action handle_key(const qubix::Key &key);
    qubix::Screen view(qubix::Builder &b) const;
};
