// Description list: labels and values aligned, with long values shortened.
#include "../demo.hpp"
#include "../control.hpp"

#include <array>
#include <optional>
#include <string_view>

namespace description_list {
namespace {
using control::Control;

enum class State { normal, long_value, disabled };
constexpr std::string_view states[] = {"Normal", "Long Value", "Disabled"};
constexpr std::string_view labels[] = {"Title", "Album", "Length"};

struct DescriptionList {
    Control<State> control{states};
    qubix::TabsState property{.vertical = true};

    std::array<std::string_view, std::size(labels)> values() const {
        bool long_value = control.state() == State::long_value;
        return {long_value ? "A Very Long Title That Does Not Fit on This Line" : "Night Train", "Platforms", "3:18"};
    }

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        if (control::row_step(key) == 0 || control.refused()) return Reply::stay;
        property.handle_key(key, std::size(labels));
        // The result line shows the start of a value that the list shortens.
        std::string_view value = values()[property.selected];
        control.result = value.size() > 24 ? value.substr(0, 24) : "";
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        auto shown = values();
        control.view(ui, {{"F/X", "Select"}}, ui.description_list(labels, shown, {
            .selected = control.disabled() ? std::nullopt : std::optional(property.selected),
        }).fill_width());
    }
};

constexpr std::string_view api[] = {"ui.descriptionList"};
constexpr std::string_view terms[] = {"properties", "details", "key value", "info"};
} // namespace

extern constexpr Demo demo = Demo::of<DescriptionList>({
    .info = {
        .name = "Description List",
        .category = Category::data,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "Show the named properties of one thing, such as a track.",
        .keys = "F/X selects a property.",
        .result = "Long values end in ... and the labels stay aligned.",
    },
    .file = "description_list",
});

} // namespace description_list
