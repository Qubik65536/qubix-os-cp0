// What the stand-ins of the kit's Ui noted, for the tests of the C++ wrapper.
#pragma once

#include <qubix.h>

#include <array>
#include <span>
#include <string>
#include <string_view>

namespace stand_ins {

/// A call to the Ui, from the start of the frame: the function, the element it made or changed, and its main argument.
struct Call {
    std::string_view function;
    qubix_element element;
    int32_t value;
};

void note(std::string_view function, qubix_element element = -1, int32_t value = 0);
std::span<const Call> calls();
void forget();
/// The status that the last frame sent for the title bar.
const qubix_status &status();
/// The last text or title given to the Ui.
std::string_view text();
/// The hints of the last screen given to qubix_ui_screen, as "key action".
std::span<const std::string> hints();
/// Calls the view that qubix_use_view set, as the kit does each frame, and says whether there was one.
bool render_view(const qubix_context &context);

/// The tests of what the binding gives an app, in app_tests.cpp. Returns how many checks failed.
int run_app_tests();

} // namespace stand_ins
