// Image: a picture with a name, and the name alone when the picture is missing.
#include "../demo.hpp"
#include "../control.hpp"

#include <algorithm>
#include <array>
#include <cstdint>
#include <string_view>

namespace image {
namespace {
using control::Control;
using qubix::Role;
using qubix::Space;

enum class State { normal, missing, disabled };
constexpr std::string_view states[] = {"Normal", "Missing", "Disabled"};
constexpr std::string_view covers[] = {"Platforms", "Harbour", "River"};
/// A cover is this many pixels square.
constexpr int side = 70;

/// Mixes two colours, at of last of the way from from to to. Whole numbers only, so that
/// every language gets the same pixels.
std::array<uint8_t, 3> mix(qubix::Color from, qubix::Color to, uint32_t at, uint32_t last) {
    auto channel = [&](uint8_t a, uint8_t b) { return static_cast<uint8_t>((a * (last - at) + b * at) / last); };
    return {channel(from.r, to.r), channel(from.g, to.g), channel(from.b, to.b)};
}

/// Picture pixels, one RGB triple each, for one cover.
std::array<uint8_t, side * side * 3> pixels;

/// A cover, different for each album: a gradient as a picture, with a shape on it.
void draw_cover(qubix::Canvas &canvas, qubix::Rect rect, const qubix::Theme &theme, size_t index) {
    const qubix::Color ends[][2] = {{theme.main, theme.highlight}, {theme.icon, theme.main}, {theme.tile, theme.highlight}};
    qubix::Color from = ends[index][0], to = ends[index][1];
    for (int row = 0; row < side; row++) {
        for (int column = 0; column < side; column++) {
            // Down, across, or along the diagonal.
            int at = index == 0 ? row : index == 1 ? column : (row + column) / 2;
            auto mixed = mix(from, to, static_cast<uint32_t>(at), side - 1);
            std::copy(mixed.begin(), mixed.end(), pixels.begin() + (row * side + column) * 3);
        }
    }
    canvas.image(rect, pixels);
    auto x = static_cast<float>(rect.x), y = static_cast<float>(rect.y);
    switch (index) {
    case 0: {
        const float corners[] = {x + 10, y + 60, x + 35, y + 15, x + 60, y + 60};
        canvas.polygon(corners, theme.tile);
        break;
    }
    case 1: {
        const float corners[] = {x + 10, y + 40, x + 60, y + 30, x + 60, y + 60, x + 10, y + 60};
        canvas.polygon(corners, theme.tile);
        break;
    }
    default: {
        const float corners[] = {x + 35, y + 10, x + 60, y + 35, x + 35, y + 60, x + 10, y + 35};
        canvas.polygon(corners, theme.background);
        break;
    }
    }
}

struct Image {
    Control<State> control{states};
    size_t chosen = 0;

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        if (control::step(key) == 0 || control.refused()) return Reply::stay;
        chosen = control::cycle(chosen, std::size(covers), key);
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        std::string_view name = covers[chosen];
        // Missing art keeps its place, with the name in it.
        auto cover = control.state() == State::missing ? ui.box().size(side, side).border(Role::main).center().child(ui.text(name).color(Role::name))
                                                       : ui.paint<draw_cover>(chosen).size(side, side);
        // The cover stays in the middle; the name follows it.
        control.view(ui, {{"Z/C", "Cover"}}, ui.row().fill_width().alignment(qubix::Align::center).disabled(control.disabled()).children(
            ui.spacer(),
            cover,
            ui.row().grow().padding_left(Space::large).child(ui.text(name))));
    }
};

constexpr std::string_view api[] = {"Canvas.image", "Canvas.fillPolygon", "ui.paint"};
constexpr std::string_view terms[] = {"picture", "cover", "album art", "thumbnail", "pixels"};
} // namespace

extern constexpr Demo demo = Demo::of<Image>({
    .info = {
        .name = "Image",
        .category = Category::views,
        .kind = Kind::recipe,
        .api = api,
        .terms = terms,
        .use = "Show a picture, such as album art, with its name beside it.",
        .keys = "Z/C chooses a cover.",
        .result = "Missing art shows the name in its place. The layout stays.",
    },
    .file = "image",
});

} // namespace image
