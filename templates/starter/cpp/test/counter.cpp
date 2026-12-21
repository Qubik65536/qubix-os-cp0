// Tests of Counter and of the kit's C++ binding, with the kit's stand-ins in place of the kit.
#include "../src/counter.hpp"
#include "stand_ins.hpp"

#include <cstdio>

namespace {

int failures = 0;

void check(bool ok, const char *test) {
    if (ok) return;
    failures++;
    std::fprintf(stderr, "failed: %s\n", test);
}

// A fresh press of a letter, such as 'c', or of a named key, such as QUBIX_KEY_ENTER.
qubix::Key letter(char key) { return {QUBIX_KEY_CHARACTER, static_cast<uint8_t>(key), true, false, false, false, false, false, false}; }
qubix::Key named(uint32_t key) { return {key, 0, true, false, false, false, false, false, false}; }

void c_adds_one_and_z_takes_one_away() {
    Counter counter;
    counter.handle_key(letter('c'));
    check(counter.value == 8, "C adds one");
    counter.handle_key(letter('z'));
    check(counter.value == 7, "Z takes one away");
}

void the_count_stays_between_0_and_65535() {
    Counter counter;
    counter.value = 0;
    counter.handle_key(named(QUBIX_KEY_LEFT));
    check(counter.value == 0, "0 is the least");
    counter.handle_key(named(QUBIX_KEY_RIGHT));
    check(counter.value == 1, "Right adds one");
    counter.value = 65535;
    counter.handle_key(named(QUBIX_KEY_RIGHT));
    check(counter.value == 65535, "65535 is the most");
}

void enter_asks_first_and_keep_is_the_starting_answer() {
    Counter counter;
    counter.handle_key(named(QUBIX_KEY_ENTER));
    counter.handle_key(named(QUBIX_KEY_ENTER));
    check(!counter.question && counter.value == 7, "Keep keeps the count");
    counter.handle_key(named(QUBIX_KEY_ENTER));
    counter.handle_key(letter('c'));
    counter.handle_key(named(QUBIX_KEY_ENTER));
    check(counter.value == 0, "Reset sets it to 0");
}

void esc_closes_the_question_then_goes_back() {
    Counter counter;
    counter.handle_key(named(QUBIX_KEY_ENTER));
    check(counter.handle_key(named(QUBIX_KEY_ESC)) == qubix::Action::stay, "Esc closes the question");
    check(counter.handle_key(named(QUBIX_KEY_ESC)) == qubix::Action::back, "Esc goes back");
}

} // namespace

int main() {
    c_adds_one_and_z_takes_one_away();
    the_count_stays_between_0_and_65535();
    enter_asks_first_and_keep_is_the_starting_answer();
    esc_closes_the_question_then_goes_back();
    failures += stand_ins::run_app_tests();
    if (failures > 0) std::fprintf(stderr, "%d checks failed\n", failures);
    return failures > 0 ? 1 : 0;
}
