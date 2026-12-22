// Runs the app's tests and those of the kit's C++ binding, with the kit's stand-ins in place of
// the kit.
#include "tests.hpp"

#include "stand_ins.hpp"

#include <cstdio>

namespace {

int failures = 0;

} // namespace

void check(bool ok, const char *test) {
    if (ok) return;
    failures++;
    std::fprintf(stderr, "failed: %s\n", test);
}

int main() {
    test_count();
    test_counter();
    failures += stand_ins::run_app_tests();
    if (failures > 0) std::fprintf(stderr, "%d checks failed\n", failures);
    return failures > 0 ? 1 : 0;
}
