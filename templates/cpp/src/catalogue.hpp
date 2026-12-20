// The catalogue: twelve categories on two pages, the demos of each, search across all of
// them, and a guide for every demo. Fn+H opens the guide, Esc goes back.
#pragma once

#include "demo.hpp"

#include <string>
#include <vector>

class Catalogue {
  public:
    /// Returns true when the app should quit.
    bool handle_key(const qubix::Key &key);
    void render(qubix::Canvas &canvas, const qubix::Context &context) const;
    int32_t tick_interval() const;
    void tick(uint32_t elapsed_ms);

  private:
    // The unit tests in test/catalogue.cpp look at the views and selections.
    friend struct CatalogueTest;

    enum class View { grid, list, search, demo };

    View view_ = View::grid;
    int category_ = 0;
    int rows_[category_count] = {};
    std::string query_;
    int found_ = 0;
    View search_from_ = View::grid;
    int open_ = 0;
    View open_from_ = View::list;
    bool guide_ = false;

    void open_demo(int index, View from);
    void start_search();
    bool grid_key(const qubix::Key &key);
    void list_key(const qubix::Key &key);
    void search_key(const qubix::Key &key);
    void demo_key(const qubix::Key &key);
    void render_grid(qubix::Canvas &canvas, const qubix::Context &context) const;
    void render_list(qubix::Canvas &canvas, const qubix::Context &context) const;
    void render_search(qubix::Canvas &canvas, const qubix::Context &context) const;
    void render_guide(qubix::Canvas &canvas, const qubix::Context &context) const;
};
