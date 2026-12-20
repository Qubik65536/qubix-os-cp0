// Event log: a scrolling record of what happened, newest at the bottom.
#include "../demo.hpp"
#include "../ui.hpp"

#include <algorithm>
#include <cstdint>
#include <string>
#include <string_view>

namespace event_log {
namespace {
constexpr std::string_view kinds[] = {"door opened", "door closed", "motion"};
constexpr int most = 20;
constexpr int rows = 6;

struct Entry {
    uint32_t second;
    int kind;
};

Entry log[most];
int count = 0, scroll = 0;
uint32_t seconds_ms = 0;

void add(int kind) {
    if (count == most) {
        std::copy(log + 1, log + most, log);
        count--;
    }
    log[count] = {seconds_ms / 1000, kind};
    count++;
    scroll = std::max(count - rows, 0);
}

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (qubix::is(key, QUBIX_KEY_BACKSPACE)) {
        count = 0;
        scroll = 0;
    }
    if (qubix::is_character(key) && key.character >= '1' && key.character <= '3') add(key.character - '1');
    auto to = ui::direction(key);
    if (to == ui::Direction::up) scroll = std::max(scroll - 1, 0);
    if (to == ui::Direction::down) scroll = std::min(scroll + 1, std::max(count - rows, 0));
    return Reply::stay;
}

/// A clock for the timestamps, while the log is open.
int32_t tick_interval() { return 1000; }

void tick(uint32_t ms) { seconds_ms = ms > UINT32_MAX - seconds_ms ? UINT32_MAX : seconds_ms + ms; }

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    if (count == 0) ui::paragraph(canvas, 30, "Press 1, 2 or 3 to log an event.", theme.text);
    for (int row = 0; scroll + row < std::min(scroll + rows, count); row++) {
        const Entry &entry = log[scroll + row];
        std::string_view kind = kinds[entry.kind];
        std::string line = ui::format("%4u s  %.*s", entry.second, static_cast<int>(kind.size()), kind.data());
        canvas.text(ui::left, 26 + row * 20, line, scroll + row + 1 == count ? theme.highlight : theme.name);
    }
    canvas.title_bar("event log");
    static constexpr qubix::Hint hints[] = {{"1-3", "log"}, {"f/x", "scroll"}, {"bksp", "clear"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"log", "history", "scroll", "timestamps"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Event log",
        .category = Category::recipes,
        .terms = terms,
        .use = "Keep the last twenty events and scroll through them.",
        .keys = "Press 1, 2 and 3 a few times. F/X scrolls, Backspace clears.",
        .result = "The newest line is highlighted. After twenty, the oldest goes.",
    },
    .file = "event_log",
    .handle_key = handle_key,
    .render = render,
    .tick_interval = tick_interval,
    .tick = tick,
};

} // namespace event_log
