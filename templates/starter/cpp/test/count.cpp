// Tests of the count and its rules.
#include "tests.hpp"

#include "model/count.hpp"

namespace {

void it_starts_at_7_and_goes_up_and_down_by_one() {
    Count count;
    check(count.value == 7, "a count starts at 7");
    count.more();
    check(count.value == 8, "more adds one");
    count.less();
    check(count.value == 7, "less takes one away");
}

void it_stays_between_0_and_65535() {
    Count count{.value = 0};
    count.less();
    check(count.value == 0, "0 is the least");
    count.value = 65535;
    count.more();
    check(count.value == 65535, "65535 is the most");
}

void a_reset_sets_it_to_0() {
    Count count;
    count.reset();
    check(count.value == 0, "a reset sets the count to 0");
}

} // namespace

void test_count() {
    it_starts_at_7_and_goes_up_and_down_by_one();
    it_stays_between_0_and_65535();
    a_reset_sets_it_to_0();
}
