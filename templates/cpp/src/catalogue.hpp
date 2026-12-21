// The catalogue: twelve categories on two pages, the demos of each, search across all of
// them, and a guide for every demo. Fn+H opens the guide, Esc goes back. Its screens are built
// with the kit's Ui.
#pragma once

#include "demo.hpp"

#include <array>
#include <string_view>
#include <vector>

/// Demos for a query, best first: names that start with it, names that contain it, demos that
/// use a public name of the kit that is the query, and then other matches. Names compare in
/// any spelling, so list_state and kit.ListState both find the List demo.
std::vector<int> search(std::string_view query);

class Catalogue {
  public:
    Catalogue();
    /// Returns true when the app should quit.
    bool handle_key(const qubix::Key &key);
    void render(qubix::Canvas &canvas, const qubix::Context &context) const;
    int32_t tick_interval() const;
    void tick(uint32_t elapsed_ms);

  private:
    // The unit tests in test/catalogue.cpp look at the screens and selections.
    friend struct CatalogueTest;

    enum class Screen { grid, list, search, demo };

    Screen screen_ = Screen::grid;
    int category_ = 0;
    /// The selection in each category's list, kept while you look elsewhere.
    std::array<qubix::ListState, category_count> lists_;
    qubix::Field query_;
    /// Letters type, so only the arrows move.
    qubix::ListState found_;
    /// The keys that are down, and the screen they went down on.
    qubix::HeldKeys held_;
    Screen search_from_ = Screen::grid;
    int open_ = 0;
    Screen open_from_ = Screen::list;
    bool guide_ = false;

    void open_demo(int index, Screen from);
    void start_search();
    bool grid_key(const qubix::Key &key);
    void list_key(const qubix::Key &key);
    void search_key(const qubix::Key &key);
    void guide_key(const qubix::Key &key);
    void demo_key(const qubix::Key &key);
    bool route_key(const qubix::Key &key);
    void view(qubix::Ui &ui) const;
};
