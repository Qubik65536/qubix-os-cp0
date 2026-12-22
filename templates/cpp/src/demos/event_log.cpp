// Event log: a scrolling record of what happened, newest at the bottom.
#include "../demo.hpp"

#include <algorithm>
#include <array>
#include <cstdint>
#include <limits>
#include <optional>
#include <string_view>

namespace event_log {
namespace {
using qubix::Role;
using qubix::Space;

constexpr std::string_view kinds[] = {"Door Opened", "Door Closed", "Motion"};
constexpr size_t max = 20;
constexpr size_t rows = 6;

struct Entry {
    uint32_t second;
    size_t kind;
};

struct EventLog {
    std::array<Entry, max> log;
    size_t count = 0;
    size_t scroll = 0;
    uint32_t clock_ms = 0;

    /// The first line in view when the newest is the last.
    size_t last_scroll() const { return count > rows ? count - rows : 0; }

    /// Logs an event, dropping the oldest when the log is full, and scrolls to it.
    void add(size_t kind) {
        if (count == max) {
            std::copy(log.begin() + 1, log.end(), log.begin());
            count--;
        }
        log[count] = {clock_ms / 1000, kind};
        count++;
        scroll = last_scroll();
    }

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        if (qubix::is(key, QUBIX_KEY_BACKSPACE)) {
            count = 0;
            scroll = 0;
        }
        if (qubix::is_character(key) && key.character >= '1' && key.character <= '3') add(key.character - '1');
        if (auto to = qubix::nav(key)) switch (*to) {
            case qubix::Nav::up: scroll = scroll > 0 ? scroll - 1 : 0; break;
            case qubix::Nav::down: scroll = std::min(scroll + 1, last_scroll()); break;
            default: break;
            }
        return Reply::stay;
    }

    /// A clock for the timestamps, while the log is open.
    std::optional<uint32_t> tick_interval() const { return 1000; }

    void tick(uint32_t elapsed_ms) {
        clock_ms = elapsed_ms > std::numeric_limits<uint32_t>::max() - clock_ms ? std::numeric_limits<uint32_t>::max() : clock_ms + elapsed_ms;
    }

    void view(qubix::Ui &ui) const {
        ui.hints({
            {"1-3", "Log"},
            {"F/X", "Scroll"},
            {"Bksp", "Clear"},
        });
        auto lines = ui.column().padding(Space::small).gap(Space::medium);
        if (count == 0) lines.child(ui.text("Press 1, 2 or 3 to log an event.").wrap());
        size_t end = std::min(scroll + rows, count);
        for (size_t index = scroll; index < end; index++) {
            bool newest = index + 1 == count;
            lines.child(ui.textf("{:>4} s  {}", log[index].second, kinds[log[index].kind]).color(newest ? Role::highlight : Role::name));
        }
        ui.add(lines);
    }
};

constexpr std::string_view api[] = {"tickInterval", "tick"};
constexpr std::string_view terms[] = {"log", "history", "scroll", "timestamps"};
} // namespace

extern constexpr Demo demo = Demo::of<EventLog>({
    .info = {
        .name = "Event Log",
        .category = Category::recipes,
        .kind = Kind::recipe,
        .api = api,
        .terms = terms,
        .use = "Keep the last twenty events and scroll through them.",
        .keys = "Press 1, 2 and 3 a few times. F/X scrolls, Backspace clears.",
        .result = "The newest line is highlighted. After twenty, the oldest goes.",
    },
    .file = "event_log",
});

} // namespace event_log
