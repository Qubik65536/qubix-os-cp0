(* The catalogue: twelve categories on two pages, the demos of each, search across all of
   them, and a guide for every demo. Fn+H opens the guide, Esc goes back. Its screens are built
   with the kit's Ui. *)

type screen = Grid | List_view | Search | Demo_view

(* Rows that fill the screen: a list alone, and a list under the search field. *)
let list_rows = 5
let search_rows = 4

(* The longest search in bytes: 24 letters, or 8 Chinese characters. *)
let max_query = 24

type t = {
  demos : Demo.t array;
  mutable screen : screen;
  mutable category : int;
  (* The selection in each category's list, kept while you look elsewhere. *)
  lists : Qubix.List_state.t array;
  query : Qubix.field;
  (* Letters type, so only the arrows move. *)
  found : Qubix.List_state.t;
  (* The keys that are down, and the screen they went down on. *)
  held : Qubix.Held_keys.t;
  mutable search_from : screen;
  mutable opened : int;
  mutable opened_from : screen;
  mutable guide : bool;
}

let create () =
  {
    demos = Array.of_list Demos.all;
    screen = Grid;
    category = 0;
    lists = Array.init (Array.length Demo.categories) (fun _ -> Qubix.List_state.make ~rows:list_rows ());
    query = Qubix.field_open max_query false;
    found = Qubix.List_state.make ~rows:search_rows ~typing:true ();
    held = Qubix.Held_keys.create ();
    search_from = Grid;
    opened = 0;
    opened_from = List_view;
    guide = false;
  }

(* The six categories of the page that has selected, as tiles in two rows of three, spaced as on
   Home, with page dots for the two pages. *)
let grid_screen selected =
  let open Qubix.Ui in
  let page = selected / Ui.per_page in
  title (if page = 0 then "catalogue" else "components");
  hints [ ("ent", "open"); ("fxzc", "move"); ("spc", "find") ];
  pages (Array.length Demo.categories / Ui.per_page) page;
  let tile_at index =
    let category = Demo.categories.(index) in
    tile (Demo.icon category) (Demo.title category) ~selected:(index = selected)
  in
  let row_at line =
    row () |> gap (Px screen_gap) |> children (List.init Ui.columns (fun column -> tile_at ((page * Ui.per_page) + (line * Ui.columns) + column)))
  in
  column () |> gap Small |> children (List.init (Ui.per_page / Ui.columns) row_at) |> add

(* The demos of a category by name. Their icons are left out, because an icon in Qubix stands for
   an app. *)
let list_screen category state names =
  let open Qubix.Ui in
  title (String.lowercase_ascii (Demo.title category));
  hints [ ("f/x", "move"); ("ent", "open"); ("spc", "find"); ("esc", "back") ];
  if names = [||] then add (empty_state "No examples here yet." ~detail:"Add one in src/demos and list it in src/demos.ml.")
  else add (list state names)

(* Search across all categories: the field, and the demos found. The title shows the input
   language, as on Home. *)
let search_screen field state names =
  let open Qubix.Ui in
  title ("find " ^ Qubix.field_label field);
  hints [ ("ent", "open"); ("fn+f/x", "move"); ("esc", "back") ];
  add (input field "~$");
  add (if names = [||] then empty_state "no example has this in its name" else list state names)

(* The guide of a demo: when to use it, which keys to try and what to check, with its source at
   the bottom. *)
let guide_screen (info : Demo.info) =
  let open Qubix.Ui in
  title (String.lowercase_ascii info.name);
  hints [ ("fn+h", "demo"); ("esc", "back") ];
  let paragraphs = column () |> gap Small |> children [ text info.use_case |> wrap |> color Name; text info.keys |> wrap; text info.result |> wrap ] in
  column () |> grow |> padding_x Medium |> padding_y Tiny
  |> children [ paragraphs; spacer (); text ("src/demos/" ^ info.file ^ ".ml") |> color Highlight ]
  |> add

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

(* The names of demos, for a list. *)
let names catalogue indexes = Array.of_list (List.map (fun index -> catalogue.demos.(index).Demo.info.name) indexes)

let open_demo catalogue index from =
  catalogue.opened <- index;
  catalogue.opened_from <- from;
  catalogue.guide <- false;
  catalogue.screen <- Demo_view

let start_search catalogue =
  catalogue.search_from <- catalogue.screen;
  Qubix.field_set_text catalogue.query "";
  catalogue.found.selected <- 0;
  catalogue.screen <- Search

let grid_key catalogue key =
  match Ui.direction key with
  | Some towards ->
      catalogue.category <- Ui.turn_page catalogue.category towards (Array.length Demo.categories);
      false
  | None ->
      if Qubix.is key Qubix.Key.enter then catalogue.screen <- List_view
      else if Qubix.is key Qubix.Key.space then start_search catalogue;
      Qubix.is key Qubix.Key.esc

let list_key catalogue key =
  if Qubix.is key Qubix.Key.space then start_search catalogue
  else
    let listed = Array.of_list (in_category catalogue catalogue.category) in
    match Qubix.List_state.handle_key catalogue.lists.(catalogue.category) key (Array.length listed) with
    | Some (Confirm index) -> open_demo catalogue listed.(index) List_view
    | Some Cancel -> catalogue.screen <- Grid
    | Some (Select _) | None -> ()

(* The field gets every key first, releases too, so that a word being spelled in Pinyin keeps
   them. The keys it ignores move through what it found. *)
let search_key catalogue (key : Qubix.key) =
  match Qubix.field_key catalogue.query key with
  | Changed -> catalogue.found.selected <- 0
  | Used -> ()
  | Ignored -> (
      let found = Array.of_list (search catalogue (Qubix.field_text catalogue.query)) in
      match Qubix.List_state.handle_key catalogue.found key (Array.length found) with
      | Some (Confirm index) -> open_demo catalogue found.(index) Search
      | Some Cancel -> catalogue.screen <- catalogue.search_from
      | Some (Select _) | None -> ())

let demo_key catalogue (key : Qubix.key) =
  if key.down && Qubix.is key Qubix.Key.help then catalogue.guide <- not catalogue.guide
  else if catalogue.guide then (if key.down && Qubix.is key Qubix.Key.esc then catalogue.guide <- false)
  else if catalogue.demos.(catalogue.opened).handle_key key = Demo.Leave then catalogue.screen <- catalogue.opened_from

(* Returns true when the app should quit. A demo and the search field see releases too, for keys
   that are held. *)
let route_key catalogue (key : Qubix.key) =
  match catalogue.screen with
  | Demo_view ->
      demo_key catalogue key;
      false
  | Search ->
      search_key catalogue key;
      false
  | _ when not key.down -> false
  | Grid -> grid_key catalogue key
  | List_view ->
      list_key catalogue key;
      false

(* What is in front: a screen, and over a demo whether its guide shows. *)
let place catalogue = (catalogue.screen, catalogue.screen = Demo_view && catalogue.guide)

(* A key held across a change of screen acts no more: the Enter that opened a demo can't also
   press its button, and the Space that opened search types nothing. *)
let handle_key catalogue (key : Qubix.key) =
  match Qubix.Held_keys.filter catalogue.held key with
  | None -> false
  | Some owned ->
      let before = place catalogue in
      let quit = route_key catalogue owned in
      let after = place catalogue in
      (if before <> after then
         let releases = Qubix.Held_keys.hand_over catalogue.held in
         (* A demo under its guide ends what its held keys started, as their release would. *)
         if before = (Demo_view, false) && snd after then
           List.iter
             (fun (release : Qubix.key) ->
               if not (release.named = key.named && release.character = key.character) then
                 ignore (catalogue.demos.(catalogue.opened).handle_key release))
             releases);
      quit

(* Only an open demo that is animating asks for time. A closed or paused one never does. *)
let tick_interval catalogue =
  if catalogue.screen <> Demo_view || catalogue.guide then None else catalogue.demos.(catalogue.opened).tick_interval ()

let tick catalogue elapsed_ms = catalogue.demos.(catalogue.opened).tick elapsed_ms

let view catalogue () =
  match catalogue.screen with
  | Grid -> grid_screen catalogue.category
  | List_view ->
      list_screen Demo.categories.(catalogue.category) catalogue.lists.(catalogue.category)
        (names catalogue (in_category catalogue catalogue.category))
  | Search -> search_screen catalogue.query catalogue.found (names catalogue (search catalogue (Qubix.field_text catalogue.query)))
  | Demo_view ->
      let demo = catalogue.demos.(catalogue.opened) in
      if catalogue.guide then guide_screen demo.info else demo.view ()

let render catalogue (_ : Qubix.context) =
  Qubix.background ();
  Qubix.Ui.frame (view catalogue)
