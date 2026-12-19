// The app: the demo catalogue of the Qubix kit. Change it into your own app.
#include "catalogue.hpp"

namespace {
Catalogue catalogue;
}

extern "C" void qubix_app_start(void) {}

extern "C" bool qubix_app_handle_key(qubix_key key) { return catalogue.handle_key(key); }

extern "C" void qubix_app_render(qubix_canvas *raw, const qubix_context *context) {
    qubix::Canvas canvas(raw);
    catalogue.render(canvas, *context);
}

extern "C" int32_t qubix_app_tick_interval(void) { return catalogue.tick_interval(); }

extern "C" void qubix_app_tick(uint32_t elapsed_ms) { catalogue.tick(elapsed_ms); }
