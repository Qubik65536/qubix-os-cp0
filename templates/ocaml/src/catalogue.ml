(* The catalogue: twelve categories on two pages, the demos of each, search across all of
   them, and a guide for every demo. Fn+H opens the guide, Esc goes back. *)

type view = Grid | List_view | Search | Demo_view

type t = {
  demos : Demo.t array;
  mutable view : view;
  mutable category : int;
  (* The selected demo in each category's list, kept while you look elsewhere. *)
  rows : int array;
  mutable query : string;
  mutable found : int;
  mutable search_from : view;
  mutable opened : int;
  mutable opened_from : view;
  mutable guide : bool;
}

let list_rows = 5
let search_rows = 4
let row_height = 26
let max_query = 24

let create () =
  {
    demos = Array.of_list Demos.all;
    view = Grid;
    category = 0;
    rows = Array.make (Array.length Demo.categories) 0;
    query = "";
    found = 0;
    search_from = Grid;
    opened = 0;
    opened_from = List_view;
    guide = false;
  }

(* The demos of a category, as indexes into the index. *)
let in_category catalogue category =
  List.filter (fun index -> catalogue.demos.(index).Demo.info.category = Demo.categories.(category)) (List.init (Array.length catalogue.demos) Fun.id)

let contains text part =
  let text = String.lowercase_ascii text and part = String.lowercase_ascii part in
  let n = String.length text and m = String.length part in
  let rec at i = i + m <= n && (String.sub text i m = part || at (i + 1)) in
  at 0

let starts_with text part = String.starts_with ~prefix:(String.lowercase_ascii part) (String.lowercase_ascii text)

(* Demos for a query, as on Home: names that start with it come first, then other matches. *)
let search catalogue query =
  let all = List.init (Array.length catalogue.demos) Fun.id in
  let info index = catalogue.demos.(index).Demo.info in
  let starts index = starts_with (info index).name query in
  let other index = contains (info index).name query || List.exists (fun term -> contains term query) (info index).terms in
  List.filter starts all @ List.filter (fun index -> (not (starts index)) && other index) all

let open_demo catalogue index from =
  catalogue.opened <- index;
  catalogue.opened_from <- from;
  catalogue.guide <- false;
  catalogue.view <- Demo_view

let start_search catalogue =
  catalogue.search_from <- catalogue.view;
  catalogue.query <- "";
  catalogue.found <- 0;
  catalogue.view <- Search

let grid_key catalogue key =
  match Ui.direction key with
  | Some towards ->
      catalogue.category <- Ui.turn_page catalogue.category towards (Array.length Demo.categories);
      false
  | None ->
      if Qubix.is key Qubix.Key.enter then catalogue.view <- List_view
      else if Qubix.is key Qubix.Key.space then start_search catalogue;
      Qubix.is key Qubix.Key.esc

let list_key catalogue key =
  let listed = in_category catalogue catalogue.category in
  let selected = catalogue.rows.(catalogue.category) in
  match Ui.direction key with
  | Some Ui.Up -> catalogue.rows.(catalogue.category) <- max 0 (selected - 1)
  | Some Ui.Down -> if selected + 1 < List.length listed then catalogue.rows.(catalogue.category) <- selected + 1
  | Some _ -> ()
  | None ->
      if Qubix.is key Qubix.Key.enter && listed <> [] then open_demo catalogue (List.nth listed selected) List_view
      else if Qubix.is key Qubix.Key.space then start_search catalogue
      else if Qubix.is key Qubix.Key.esc then catalogue.view <- Grid

let search_key catalogue (key : Qubix.key) =
  let found = search catalogue catalogue.query in
  let add character =
    if String.length catalogue.query < max_query then begin
      catalogue.query <- catalogue.query ^ String.make 1 character;
      catalogue.found <- 0
    end
  in
  match Qubix.character key with
  | Some character -> if not (key.ctrl || key.alt) then add character
  | None ->
      if Qubix.is key Qubix.Key.space then add ' '
      else if Qubix.is key Qubix.Key.backspace then begin
        if catalogue.query <> "" then catalogue.query <- String.sub catalogue.query 0 (String.length catalogue.query - 1);
        catalogue.found <- 0
      end
      else if Qubix.is key Qubix.Key.up then catalogue.found <- max 0 (catalogue.found - 1)
      else if Qubix.is key Qubix.Key.down then (if catalogue.found + 1 < List.length found then catalogue.found <- catalogue.found + 1)
      else if Qubix.is key Qubix.Key.enter && found <> [] then open_demo catalogue (List.nth found catalogue.found) Search
      else if Qubix.is key Qubix.Key.esc then catalogue.view <- catalogue.search_from

let demo_key catalogue (key : Qubix.key) =
  if key.down && Qubix.is key Qubix.Key.help then catalogue.guide <- not catalogue.guide
  else if catalogue.guide then (if key.down && Qubix.is key Qubix.Key.esc then catalogue.guide <- false)
  else if catalogue.demos.(catalogue.opened).handle_key key = Demo.Leave then catalogue.view <- catalogue.opened_from

(* Returns true when the app should quit. A demo sees releases too, for keys that are held. *)
let handle_key catalogue (key : Qubix.key) =
  match catalogue.view with
  | Demo_view ->
      demo_key catalogue key;
      false
  | _ when not key.down -> false
  | Grid -> grid_key catalogue key
  | List_view ->
      list_key catalogue key;
      false
  | Search ->
      search_key catalogue key;
      false

(* Only an open demo that is animating asks for time. A closed or paused one never does. *)
let tick_interval catalogue =
  if catalogue.view <> Demo_view || catalogue.guide then None else catalogue.demos.(catalogue.opened).tick_interval ()

let tick catalogue elapsed_ms = catalogue.demos.(catalogue.opened).tick elapsed_ms

let draw_rows catalogue top rows indexes selected =
  let first = max 0 (selected + 1 - rows) in
  List.iteri
    (fun position index ->
      if position >= first && position < first + rows then
        Qubix.list_item (Qubix.rect 4 (top + ((position - first) * row_height)) 312 row_height) Qubix.Icon.none
          catalogue.demos.(index).Demo.info.name (position = selected))
    indexes

let render_grid catalogue =
  let page = catalogue.category / Ui.per_page in
  for slot = 0 to Ui.per_page - 1 do
    let category = Demo.categories.((page * Ui.per_page) + slot) in
    Qubix.tile (Ui.tile_rect slot) (Demo.icon category) (Demo.title category) ((page * Ui.per_page) + slot = catalogue.category)
  done;
  Qubix.title_bar (if page = 0 then "catalogue" else "components");
  Qubix.hint_bar [ ("ent", "open"); ("fxzc", "move"); ("spc", "find") ] (Array.length Demo.categories / Ui.per_page) page

let render_list catalogue (context : Qubix.context) =
  let listed = in_category catalogue catalogue.category in
  draw_rows catalogue 22 list_rows listed catalogue.rows.(catalogue.category);
  if listed = [] then
    ignore (Ui.paragraph 30 "No examples here yet. Add one in src/demos and list it in src/demos.ml." context.theme.text);
  Qubix.title_bar (String.lowercase_ascii (Demo.title Demo.categories.(catalogue.category)));
  Qubix.hint_bar [ ("f/x", "move"); ("ent", "open"); ("spc", "find"); ("esc", "back") ] 0 0

let render_search catalogue (context : Qubix.context) =
  Qubix.text_field (Qubix.rect 4 22 312 23) "~$" catalogue.query;
  let found = search catalogue catalogue.query in
  draw_rows catalogue 48 search_rows found catalogue.found;
  if found = [] then Qubix.text 12 58 "no example has this in its name" context.theme.text;
  Qubix.title_bar "find";
  Qubix.hint_bar [ ("ent", "open"); ("esc", "back") ] 0 0

let render_guide catalogue (context : Qubix.context) =
  let theme = context.theme and info = catalogue.demos.(catalogue.opened).Demo.info in
  let y = Ui.paragraph 26 info.use_case theme.name in
  let y = Ui.paragraph (y + 4) info.keys theme.text in
  ignore (Ui.paragraph (y + 4) info.result theme.text);
  Qubix.text Ui.left 138 ("src/demos/" ^ info.file ^ ".ml") theme.highlight;
  Qubix.title_bar (String.lowercase_ascii info.name);
  Qubix.hint_bar [ ("fn+h", "demo"); ("esc", "back") ] 0 0

let render catalogue context =
  Qubix.background ();
  match catalogue.view with
  | Grid -> render_grid catalogue
  | List_view -> render_list catalogue context
  | Search -> render_search catalogue context
  | Demo_view -> if catalogue.guide then render_guide catalogue context else catalogue.demos.(catalogue.opened).render context
