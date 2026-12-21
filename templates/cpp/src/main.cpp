// The app: the demo catalogue of the Qubix kit. Change it into your own app.
//
// The catalogue draws its frames itself, so it registers with QUBIX_RENDER_APP; an app whose
// screens return a qubix::Screen registers with QUBIX_APP instead.
#include "catalogue.hpp"

QUBIX_RENDER_APP(Catalogue)
