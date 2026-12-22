// What the Counter screen does with a key, and what it shows.
#include "screens/counter.hpp"

namespace {

enum class Command { less, more, reset, back };
using qubix::Binding;
constexpr auto keys = qubix::Bindings<Command, 4>({{
    Binding<Command>::repeatable(Command::less, qubix::trigger::left, "-"),
    Binding<Command>::repeatable(Command::more, qubix::trigger::right, "+"),
    Binding<Command>::press(Command::reset, qubix::trigger::enter, "Reset"),
    Binding<Command>::press(Command::back, qubix::trigger::esc, "Back"),
}}).group(Command::less, Command::more, "Count");

} // namespace

qubix::Action Counter::handle_key(const qubix::Key &key) {
    using Outcome = qubix::Confirmation::Outcome;
    if (question) {
        Outcome outcome = question->handle_key(key);
        if (outcome == Outcome::pending) return qubix::Action::stay;
        if (outcome == Outcome::confirmed) count.reset();
        // The Esc that closes the question can't also leave the counter.
        question.reset();
        return qubix::Action::stay;
    }
    std::optional<Command> command = keys.match(key);
    if (!command) return qubix::Action::stay;
    switch (*command) {
    case Command::less:
        count.less();
        break;
    case Command::more:
        count.more();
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
        .title = "Counter",
        .body = b.column()
                    .children(b.text(b.format("{}", count.value)).font(qubix::Font::clock), b.text("Count").color(qubix::Role::muted))
                    .gap(qubix::Space::medium)
                    .center()
                    .grow(),
        .hints = keys.hints(),
        .modal = question ? std::optional(b.question(*question)) : std::nullopt,
    };
}
