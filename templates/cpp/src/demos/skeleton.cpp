// Skeleton: grey bars in the shape of the content, while it loads.
#include "../demo.hpp"
#include "../control.hpp"

#include <string_view>

namespace skeleton {
namespace {
using control::Control;
using qubix::Role;
using qubix::Space;

enum class State { normal, no_results, disabled };
constexpr std::string_view states[] = {"Normal", "No Results", "Disabled"};
constexpr std::string_view files[] = {"notes.txt", "photo.jpg", "track.mp3"};
constexpr std::string_view size = "2 KB";
/// How long the bars guess the names are, in characters, so that they look like names.
constexpr size_t guesses[] = {15, 12, 10};

struct Skeleton {
    Control<State> control{states};
    bool loaded = false;

    /// The guide picked another state.
    void state_changed() {
        loaded = false;
    }

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        if (!qubix::is(key, QUBIX_KEY_ENTER) || control.refused()) return Reply::stay;
        loaded = !loaded;
        control.result = loaded ? "Loaded" : "Loading";
        return Reply::stay;
    }

    /// The same rows loading and loaded, so nothing jumps when the content arrives.
    qubix::Element rows(qubix::Ui &ui) const {
        auto column = ui.column().fill_width().gap(Space::medium);
        for (size_t index = 0; index < std::size(files); index++) {
            column.child(ui.row().children(
                loaded ? ui.text(files[index]).color(Role::name) : ui.skeleton(guesses[index]),
                ui.spacer(),
                loaded ? ui.text(size) : ui.skeleton(size.size())));
        }
        return column;
    }

    void view(qubix::Ui &ui) const {
        bool empty = loaded && control.state() == State::no_results;
        auto content = empty ? ui.empty_state("This folder is empty.") : rows(ui);
        control.view(ui, {{"Ent", "Load"}}, content.disabled(control.disabled()));
    }
};

constexpr std::string_view api[] = {"ui.skeleton", "ui.emptyState"};
constexpr std::string_view terms[] = {"loading", "placeholder", "shimmer", "empty"};
} // namespace

extern constexpr Demo demo = Demo::of<Skeleton>({
    .info = {
        .name = "Skeleton",
        .category = Category::feedback,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "Show rows that are on their way, such as a folder being read.",
        .keys = "Enter loads or unloads.",
        .result = "Rows keep their places when content arrives. Empty says so.",
    },
    .file = "skeleton",
});

} // namespace skeleton
