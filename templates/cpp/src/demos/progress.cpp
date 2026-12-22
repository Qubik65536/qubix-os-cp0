// Progress: how much of a known amount of work is done.
#include "../demo.hpp"
#include "../control.hpp"

#include <algorithm>
#include <string_view>

namespace progress {
namespace {
using control::Control;
using qubix::Role;
using qubix::Space;

enum class State { normal, paused, disabled };
constexpr std::string_view states[] = {"Normal", "Paused", "Disabled"};

struct Progress {
    Control<State> control{states};
    int done = 60;

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        int step = control::step(key);
        if (step == 0 || control.refused()) return Reply::stay;
        if (control.state() == State::paused) {
            control.result = "It's paused: the value stays.";
            return Reply::stay;
        }
        done = std::clamp(done + step * 10, 0, 100);
        control.result = done == 100 ? "Copied" : "";
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        bool paused = control.state() == State::paused;
        control.view(ui, {{"Z/C", "-/+"}}, ui.column().fill_width().gap(Space::medium).children(
            ui.text("Copying holiday.mp4").color(Role::name),
            ui.progress(static_cast<uint8_t>(done), {
                .caption = ui.print("{}%{}", done, paused ? "  Paused" : ""),
                .muted = control.state() != State::normal,
            })));
    }
};

constexpr std::string_view api[] = {"ui.progress"};
constexpr std::string_view terms[] = {"progress bar", "percent", "copy"};
} // namespace

extern constexpr Demo demo = Demo::of<Progress>({
    .info = {
        .name = "Progress",
        .category = Category::feedback,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "Show work of known size, such as copying a file.",
        .keys = "C advances, Z goes back.",
        .result = "Paused keeps the known value instead of resetting it.",
    },
    .file = "progress",
});

} // namespace progress
