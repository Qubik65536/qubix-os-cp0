// Alignment: text from the left, centred, or from the right.
#include "../demo.hpp"

#include <string_view>

namespace alignment {
namespace {
using qubix::Justify;
using qubix::Role;
using qubix::Space;

constexpr std::string_view sample = "Battery 82%";

struct Alignment {
    Justify side = Justify::start;

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        if (auto to = qubix::nav(key)) switch (*to) {
            case qubix::Nav::left: side = side == Justify::end ? Justify::center : Justify::start; break;
            case qubix::Nav::right: side = side == Justify::start ? Justify::center : Justify::end; break;
            default: break;
            }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.hints({
            {"z/c", "align"},
            {"esc", "back"},
        });
        std::string_view code = side == Justify::center ? "x + (width - text width) / 2" : side == Justify::end ? "ends at the right edge" : "starts at x";
        ui.add(ui.column().padding(Space::large).gap(Space::large).children(
            ui.row().height(qubix::row_height).alignment(qubix::Align::center).justify(side).padding_x(Space::medium).border(Role::main)
                .child(ui.text(sample).color(Role::name)),
            ui.text(code).color(Role::highlight)));
    }
};

constexpr std::string_view api[] = {"Justify", "Align"};
constexpr std::string_view terms[] = {"drawRightAligned", "measure", "centre", "center"};
} // namespace

extern constexpr Demo demo = Demo::of<Alignment>({
    .info = {
        .name = "Alignment",
        .category = Category::style,
        .kind = Kind::helper,
        .api = api,
        .terms = terms,
        .use = "Numbers line up on the right, titles on the left, single words in the middle.",
        .keys = "Z/C moves the text left, centre and right.",
        .result = "measure gives the width, so centring is plain arithmetic.",
    },
    .file = "alignment",
});

} // namespace alignment
