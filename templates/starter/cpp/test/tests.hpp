// What the files of tests share.
#pragma once

// Counts a check that fails, and says which one it was.
void check(bool ok, const char *test);

// The tests of one file each. main.cpp calls them.
void test_count();
void test_counter();
