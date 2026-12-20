// Image: a picture with a name, and the name alone when the picture is missing.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <cstdint>
#include <string_view>

namespace image {
namespace {
constexpr std::string_view states[] = {"Normal", "Missing", "Disabled"};
constexpr std::string_view covers[] = {"Platforms", "Harbour", "River"};
constexpr int side = 70;

int state = 0, chosen = 0;
std::string_view result;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (control::change_state(state, 3, key)) {
        result = {};
        return Reply::stay;
    }
    if (control::step(key) == 0) return Reply::stay;
    if (state == 2) {
        result = control::disabled_result;
        return Reply::stay;
    }
    chosen = control::cycle(chosen, 3, key);
    return Reply::stay;
}

/// One channel, step of steps of the way from a to b. Whole numbers only, so that every
/// language gets the same pixels.
uint8_t channel(uint8_t a, uint8_t b, unsigned step, unsigned steps) { return static_cast<uint8_t>((a * (steps - step) + b * step) / steps); }

/// Picture pixels, one RGB triple each, for a cover of 70 by 70.
uint8_t pixels[side * side * 3];

/// A cover, different for each album: a gradient as a picture, with a shape on it.
void draw_cover(qubix::Canvas &canvas, const qubix::Theme &theme, qubix::Rect rect, int index) {
    const qubix::Color ends[][2] = {{theme.main, theme.highlight}, {theme.icon, theme.main}, {theme.tile, theme.highlight}};
    qubix::Color from = ends[index][0], to = ends[index][1];
    for (unsigned row = 0; row < side; row++)
        for (unsigned column = 0; column < side; column++) {
            // Down, across, or along the diagonal.
            unsigned at = index == 0 ? row : index == 1 ? column : (row + column) / 2;
            uint8_t *pixel = pixels + (row * side + column) * 3;
            pixel[0] = channel(from.r, to.r, at, side - 1);
            pixel[1] = channel(from.g, to.g, at, side - 1);
            pixel[2] = channel(from.b, to.b, at, side - 1);
        }
    canvas.image(rect, pixels);
    float x = static_cast<float>(rect.x), y = static_cast<float>(rect.y);
    if (index == 0) {
        const float corners[] = {x + 10, y + 60, x + 35, y + 15, x + 60, y + 60};
        canvas.polygon(corners, theme.tile);
    } else if (index == 1) {
        const float corners[] = {x + 10, y + 40, x + 60, y + 30, x + 60, y + 60, x + 10, y + 60};
        canvas.polygon(corners, theme.tile);
    } else {
        const float corners[] = {x + 35, y + 10, x + 60, y + 35, x + 35, y + 60, x + 10, y + 35};
        canvas.polygon(corners, theme.background);
    }
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    qubix::Rect rect{125, 46, side, side};
    if (state == 1) {
        canvas.stroke(rect, 1, theme.main);
        canvas.text(rect.x + (rect.w - qubix::text_width(covers[chosen])) / 2, 77, covers[chosen], theme.name);
    } else {
        draw_cover(canvas, theme, rect, chosen);
    }
    canvas.text(210, 77, covers[chosen], theme.text);
    static constexpr qubix::Hint hints[] = {{"z/c", "cover"}};
    control::frame(canvas, context, {"Image", states, state, result, hints});
}

constexpr std::string_view terms[] = {"picture", "cover", "album art", "thumbnail", "Canvas.image", "pixels"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Image",
        .category = Category::views,
        .terms = terms,
        .use = "A picture, such as album art, with its name beside it.",
        .keys = "Z/C chooses a cover. F/X: Normal, Missing and Disabled.",
        .result = "Missing art shows the name in its place. The layout stays.",
    },
    .file = "image",
    .handle_key = handle_key,
    .render = render,
};

} // namespace image
