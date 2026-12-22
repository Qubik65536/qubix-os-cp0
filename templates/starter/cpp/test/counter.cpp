// Tests of the Counter screen: each presses keys and checks what changed.
#include "tests.hpp"

#include "screens/counter.hpp"

namespace {

// A fresh press of a letter, such as 'c', or of a named key, such as QUBIX_KEY_ENTER.
qubix::Key letter(char key) { return {QUBIX_KEY_CHARACTER, static_cast<uint8_t>(key), true, false, false, false, false, false, false}; }
qubix::Key named(uint32_t key) { return {key, 0, true, false, false, false, false, false, false}; }

void c_adds_one_and_z_takes_one_away() {
    Counter counter;
    counter.handle_key(letter('c'));
    check(counter.count.value == 8, "C adds one");
    counter.handle_key(letter('z'));
    check(counter.count.value == 7, "Z takes one away");
}

void right_and_left_do_the_same() {
    Counter counter;
    counter.handle_key(named(QUBIX_KEY_RIGHT));
    check(counter.count.value == 8, "Right adds one");
    counter.handle_key(named(QUBIX_KEY_LEFT));
    check(counter.count.value == 7, "Left takes one away");
}

void enter_asks_first_and_keep_is_the_starting_answer() {
    Counter counter;
    counter.handle_key(named(QUBIX_KEY_ENTER));
    counter.handle_key(named(QUBIX_KEY_ENTER));
    check(!counter.question && counter.count.value == 7, "Keep keeps the count");
    counter.handle_key(named(QUBIX_KEY_ENTER));
    counter.handle_key(letter('c'));
    counter.handle_key(named(QUBIX_KEY_ENTER));
    check(counter.count.value == 0, "Reset sets it to 0");
}

void esc_closes_the_question_then_goes_back() {
    Counter counter;
    counter.handle_key(named(QUBIX_KEY_ENTER));
    check(counter.handle_key(named(QUBIX_KEY_ESC)) == qubix::Action::stay, "Esc closes the question");
    check(counter.handle_key(named(QUBIX_KEY_ESC)) == qubix::Action::back, "Esc goes back");
}

} // namespace

void test_counter() {
    c_adds_one_and_z_takes_one_away();
    right_and_left_do_the_same();
    enter_asks_first_and_keep_is_the_starting_answer();
    esc_closes_the_question_then_goes_back();
}
