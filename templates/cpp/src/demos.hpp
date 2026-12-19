// The index of demos, in catalogue order within each category.
#pragma once

#include "demo.hpp"

#include <span>

/// Every demo. src/demos.cpp lists them.
std::span<const Demo *const> all_demos();
