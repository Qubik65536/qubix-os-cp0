// What Counter does with a key, and what it shows.
#include "counter.hpp"

#include <algorithm>

namespace {

enum class Command { less, more, reset, back };
using qubix::Binding;
constexpr auto keys = qubix::Bindings<Command, 4>({{
    Binding<Command>::repeatable(Command::less, qubix::trigger::left, "-"),
    Binding<Command>::repeatable(Command::more, qubix::trigger::right, "+"),
    Binding<Command>::press(Command::reset, qubix::trigger::enter, "reset"),
    Binding<Command>::press(Command::back, qubix::trigger::esc, "back"),
}}).group(Command::less, Command::more, "count");

} // namespace

qubix::Action Counter::handle_key(const qubix::Key &key) {
    using Outcome = qubix::Confirmation::Outcome;
    if (question) {
        Outcome outcome = question->handle_key(key);
        if (outcome == Outcome::pending) return qubix::Action::stay;
        if (outcome == Outcome::confirmed) value = 0;
        // The Esc that closes the question can't also leave the counter.
        question.reset();
        return qubix::Action::stay;
    }
    std::optional<Command> command = keys.match(key);
    if (!command) return qubix::Action::stay;
    switch (*command) {
    case Command::less:
        value = static_cast<uint16_t>(std::clamp(value - 1, 0, UINT16_MAX));
        break;
    case Command::more:
        value = static_cast<uint16_t>(std::clamp(value + 1, 0, UINT16_MAX));
        break;
    case Command::reset:
        // Keep starts selected, so a second Enter keeps the count.
        question.emplace(qubix::Confirmation::Options{.message = "Reset the count to 0?",
                                                      .confirm_label = "Reset",
                                                      .cancel_label = "Keep",
                                                      .default_choice = qubix::Confirmation::Choice::cancel});
        break;
    case Command::back:
        return qubix::Action::back;
    }
    return qubix::Action::stay;
}

qubix::Screen Counter::view(qubix::Builder &b) const {
    return {
        .title = "counter",
        .body = b.column()
                    .children(b.text(b.format("{}", value)).font(qubix::Font::clock), b.text("count").color(qubix::Role::muted))
                    .gap(qubix::Space::medium)
                    .center()
                    .grow(),
        .hints = keys.hints(),
        .modal = question ? std::optional(b.question(*question)) : std::nullopt,
    };
}
