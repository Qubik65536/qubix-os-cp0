(* Tests for the catalogue: page turning, search, guides that fit, every screen in both themes,
   and the demos that compute something. *)

open Catalogue_app

let check label condition = if not condition then failwith ("failed: " ^ label)
let key ?(character = '\000') named = { Qubix.named; character; down = true; ctrl = false; alt = false }
let typed character = key ~character Qubix.Key.character
let type_text catalogue text = String.iter (fun c -> ignore (Catalogue.handle_key catalogue (typed c))) text
let press catalogue named = Catalogue.handle_key catalogue (key named)
let index_of name = List.hd (List.filter (fun index -> (List.nth Demos.all index).Demo.info.name = name) (List.init (List.length Demos.all) Fun.id))

(* Leaves a demo, pressing Esc as often as it keeps Esc for itself. *)
let leave_demo catalogue = while catalogue.Catalogue.view = Catalogue.Demo_view do ignore (press catalogue Qubix.Key.esc) done

let test_pages () =
  check "pages turn at the side edges" (Ui.turn_page 2 Ui.Right 12 = 6 && Ui.turn_page 6 Ui.Left 12 = 2 && Ui.turn_page 5 Ui.Right 12 = 9);
  check "pages stop at the outer edges" (Ui.turn_page 0 Ui.Left 12 = 0 && Ui.turn_page 0 Ui.Up 12 = 0 && Ui.turn_page 11 Ui.Right 12 = 11);
  check "a partial page ends at its last tile" (Ui.turn_page 5 Ui.Right 10 = 9 && Ui.turn_page 8 Ui.Down 10 = 8 && Ui.turn_page 5 Ui.Right 8 = 7);
  let catalogue = Catalogue.create () in
  type_text catalogue "ccc";
  check "C past the right edge turns to the components" (catalogue.category = 6);
  type_text catalogue "z";
  check "Z turns back" (catalogue.category = 2)

let test_search () =
  let catalogue = Catalogue.create () in
  ignore (press catalogue Qubix.Key.space);
  type_text catalogue "drawTile";
  ignore (press catalogue Qubix.Key.enter);
  check "search finds kit functions" (catalogue.view = Catalogue.Demo_view && catalogue.opened = index_of "Tiles");
  leave_demo catalogue;
  check "Esc returns to the query" (catalogue.view = Catalogue.Search && catalogue.query = "drawTile");
  ignore (press catalogue Qubix.Key.esc);
  check "Esc leaves the search" (catalogue.view = Catalogue.Grid);
  List.iter
    (fun (query, name) ->
      match Catalogue.search catalogue query with
      | first :: _ -> check ("other names: " ^ query) (catalogue.demos.(first).info.name = name)
      | [] -> check ("other names: " ^ query) false)
    [ ("Choices", "Radio"); ("Toggle", "Button"); ("Focus trap", "Dialog"); ("Confirmation", "Dialog") ];
  let catalogue = Catalogue.create () in
  ignore (press catalogue Qubix.Key.space);
  type_text catalogue "qqq";
  ignore (press catalogue Qubix.Key.enter);
  check "an empty search opens nothing" (catalogue.view = Catalogue.Search)

let test_selection () =
  let catalogue = Catalogue.create () in
  ignore (press catalogue Qubix.Key.enter);
  type_text catalogue "x";
  ignore (press catalogue Qubix.Key.enter);
  let opened = catalogue.opened in
  ignore (press catalogue Qubix.Key.help);
  check "Fn+H opens the guide" catalogue.guide;
  check "a guide asks for no ticks" (Catalogue.tick_interval catalogue = None);
  ignore (press catalogue Qubix.Key.esc);
  check "Esc closes the guide" (not catalogue.guide);
  leave_demo catalogue;
  check "a list keeps its selection across a demo" (catalogue.view = Catalogue.List_view && catalogue.rows.(0) = 1);
  ignore (press catalogue Qubix.Key.enter);
  check "the same demo opens again" (catalogue.opened = opened);
  check "Esc on the grid quits" (press (Catalogue.create ()) Qubix.Key.esc)

let test_demos () =
  let names = List.map (fun (demo : Demo.t) -> demo.info.name) Demos.all in
  check "72 demos" (List.length Demos.all = 72);
  List.iteri
    (fun index (demo : Demo.t) ->
      let lines = Ui.line_count demo.info.use_case + Ui.line_count demo.info.keys + Ui.line_count demo.info.result in
      check ("the guide of " ^ demo.info.name ^ " fits above its source path") (lines <= 8);
      let file = String.map (fun c -> if c = ' ' then '_' else Char.lowercase_ascii c) demo.info.name in
      (* The List demo can't be list.ml: that would hide OCaml's own List module. *)
      check ("the file of " ^ demo.info.name) (demo.info.file = if file = "list" then "list_screen" else file);
      check ("the name " ^ demo.info.name ^ " is unique") (not (List.mem demo.info.name (List.filteri (fun other _ -> other > index) names))))
    Demos.all;
  check "extra hints give way when the bar is full"
    (List.length (Control.hints_for [ ("ent", "act") ]) = 3
    && Control.hint_width (Control.hints_for [ ("z/c", "move"); ("ent", "save"); ("esc", "cancel") ]) <= Qubix.width);
  check "precedence" (Arithmetic.evaluate "(1 + 2) * 3 / 4" = Some 2.25);
  List.iter (fun text -> check text (Arithmetic.evaluate text = None)) [ ""; "1 +"; "1 / 0"; "(2"; "2)"; "abc" ];
  check "whole numbers" (Form.whole_number "12" = Some 12 && Form.whole_number "+1_2" = Some 12 && Form.whole_number "-0" = Some 0);
  List.iter (fun text -> check ("not a whole number: " ^ text) (Form.whole_number text = None)) [ ""; "+"; "x"; "_1"; "1_"; "-3"; "1 2" ]

(* Two themes that differ in every role, since the stand-ins have no theme files. *)
let theme shade =
  {
    Qubix.main = shade;
    text_on_main = shade + 1;
    highlight = shade + 2;
    background = shade + 3;
    tile = shade + 4;
    selected_tile = shade + 5;
    icon = shade + 6;
    name = shade + 7;
    text = shade + 8;
    wallpaper = shade + 9;
    selected_fill = shade = 0;
  }

let status =
  { Qubix.battery = 82; charging = false; wifi = 3; hour = 14; minute = 7; year = 2026; month = 12; day = 18; uptime = 192; cap = 0 }

let test_rendering () =
  List.iter
    (fun shade ->
      let context = { Qubix.theme = theme shade; status } in
      let catalogue = Catalogue.create () in
      Array.iteri
        (fun category _ ->
          catalogue.category <- category;
          catalogue.view <- Catalogue.Grid;
          Catalogue.render catalogue context;
          catalogue.view <- Catalogue.List_view;
          Catalogue.render catalogue context)
        Demo.categories;
      Array.iteri
        (fun index _ ->
          Catalogue.open_demo catalogue index Catalogue.List_view;
          Catalogue.render catalogue context;
          catalogue.guide <- true;
          Catalogue.render catalogue context)
        catalogue.demos)
    [ 0; 0x404040 ]

let () =
  test_pages ();
  test_search ();
  test_selection ();
  test_demos ();
  test_rendering ();
  print_endline "catalogue: all tests passed"
