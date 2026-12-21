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

(* The guide of a demo: its states, if it has some, at the place the demo shows them; when to use
   it, which keys to try and what to check; and at the bottom what kind of demo it is and its
   source. *)
let guide_screen (demo : Demo.t) =
  let open Qubix.Ui in
  let info = demo.info in
  title (String.lowercase_ascii info.name);
  (match demo.states with
  | Some states ->
      hints [ ("z/c", "state"); ("fn+h", "demo"); ("esc", "back") ];
      add (tabs ~style:Segmented { (Qubix.Tabs_state.make ()) with selected = states.current () } states.names)
  | None -> hints [ ("fn+h", "demo"); ("esc", "back") ]);
  let paragraphs = column () |> gap Small |> children [ text info.use_case |> wrap |> color Name; text info.keys |> wrap; text info.result |> wrap ] in
  column () |> grow |> padding_x Medium |> padding_y Tiny
  |> children [ paragraphs; spacer (); text (Demo.label info.kind); text ("src/demos/" ^ info.file ^ ".ml") |> color Highlight ]
  |> add

(* The demos of a category, as indexes into the index. *)
let in_category catalogue category =
  List.filter (fun index -> catalogue.demos.(index).Demo.info.category = Demo.categories.(category)) (List.init (Array.length catalogue.demos) Fun.id)

(* The longest name that search compares, in bytes, as in the other languages. *)
let longest_name = 64

(* A name as search compares it: in lowercase, without the underscores, spaces and dashes that part
   words, so list_window, listWindow and "list window" are the same. *)
let normalize text =
  let kept = Buffer.create longest_name in
  String.iter
    (fun c -> if c <> '_' && c <> ' ' && c <> '-' && Buffer.length kept < longest_name then Buffer.add_char kept (Char.lowercase_ascii c))
    text;
  Buffer.contents kept

(* The last part of a qualified name: ListState in kit.ListState. *)
let last_part name =
  match String.rindex_opt name '.' with Some dot -> String.sub name (dot + 1) (String.length name - dot - 1) | None -> name

let contains text part =
  let n = String.length text and m = String.length part in
  let rec at i = i + m <= n && (String.sub text i m = part || at (i + 1)) in
  at 0

(* Whether a demo matches, best first: 0 when its name starts with the query, 1 when its name
   contains it, 2 when the query is one of its public names, 3 when a public name or another term
   contains it, and none otherwise. A qualified query such as kit.ListState also matches by its
   last part. *)
let rank (info : Demo.info) query =
  let wanted = normalize query and short = normalize (last_part query) and name = normalize info.name in
  if wanted = "" || String.starts_with ~prefix:wanted name then Some 0
  else if contains name wanted then Some 1
  else if List.exists (fun api -> normalize (last_part api) = short) info.api then Some 2
  else if
    List.exists (fun api -> contains (normalize api) wanted || contains (normalize api) short) info.api
    || List.exists (fun term -> contains (normalize term) wanted) info.terms
  then Some 3
  else None

(* Demos for a query, as on Home: names that start with it come first, then the other ranks. *)
let search catalogue query =
  let ranked = List.init (Array.length catalogue.demos) (fun index -> (rank catalogue.demos.(index).Demo.info query, index)) in
  List.concat_map (fun wanted -> List.filter_map (fun (found, index) -> if found = Some wanted then Some index else None) ranked) [ 0; 1; 2; 3 ]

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

(* In the guide of a control demo, Z/C picks its state, as the strip on top shows. *)
let guide_key catalogue (key : Qubix.key) =
  if key.down then begin
    if Qubix.is key Qubix.Key.esc && not key.repeat then catalogue.guide <- false;
    match catalogue.demos.(catalogue.opened).states with
    | Some states -> (
        let now = states.current () in
        match Ui.direction key with
        | Some Ui.Left when now > 0 -> states.pick (now - 1)
        | Some Ui.Right when now + 1 < Array.length states.names -> states.pick (now + 1)
        | _ -> ())
    | None -> ()
  end

let demo_key catalogue (key : Qubix.key) =
  if key.down && Qubix.is key Qubix.Key.help then catalogue.guide <- not catalogue.guide
  else if catalogue.guide then guide_key catalogue key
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
      (* Fn+H opens the guide here, not the help of the kit. *)
      Qubix.Ui.own_help ();
      if catalogue.guide then guide_screen demo else demo.view ()

let render catalogue (_ : Qubix.context) =
  Qubix.background ();
  Qubix.Ui.frame (view catalogue)
