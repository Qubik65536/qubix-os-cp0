// Switch: turns a setting on or off at once, with the value in words too.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <string_view>

// The namespace has a trailing underscore: switch is a keyword in C++.
namespace switch_ {
namespace {
constexpr std::string_view states[] = {"Normal", "Compact", "Disabled"};

int state = 0;
bool on = false;
std::string_view result;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (control::change_state(state, 3, key)) {
        result = {};
        return Reply::stay;
    }
    if (!qubix::is(key, QUBIX_KEY_ENTER)) return Reply::stay;
    if (state == 2) {
        result = control::disabled_result;
        return Reply::stay;
    }
    on = !on;
    result = on ? "Sound muted" : "Sound on";
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    bool muted = state == 2;
    qubix::Rect track{200, 72, 36, 16};
    canvas.fill(track, on && !muted ? theme.main : theme.tile);
    canvas.stroke(track, 1, muted ? theme.wallpaper : theme.main);
    canvas.fill({on ? 222 : 202, 74, 12, 12}, muted ? theme.wallpaper : theme.highlight);
    if (state != 1) canvas.text(70, 76, "Mute sound", muted ? theme.wallpaper : theme.name);
    canvas.text(246, 76, on ? "on" : "off", theme.text);
    static constexpr qubix::Hint hints[] = {{"ent", "switch"}};
    control::frame(canvas, context, {"Switch", states, state, result, hints});
}

constexpr std::string_view terms[] = {"toggle switch", "on off", "setting"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Switch",
        .category = Category::actions,
        .terms = terms,
        .use = "A setting that applies at once, such as Mute in Quick Controls.",
        .keys = "Enter switches. F/X: Normal, Compact and Disabled.",
        .result = "The word on or off repeats the position, even in Compact.",
    },
    .file = "switch",
    .handle_key = handle_key,
    .render = render,
};

} // namespace switch_
