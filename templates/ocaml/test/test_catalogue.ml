(* Tests for the catalogue: page turning, search, guides that fit and the calculator. *)

open Catalogue_app

let check label condition = if not condition then failwith ("failed: " ^ label)
let key ?(character = '\000') named = { Qubix.named; character; down = true; ctrl = false; alt = false }
let typed character = key ~character Qubix.Key.character

let () =
  let catalogue = Catalogue.create () in
  String.iter (fun c -> ignore (Catalogue.handle_key catalogue (typed c))) "ccc";
  check "C turns the page" (catalogue.category = 6);
  let catalogue = Catalogue.create () in
  ignore (Catalogue.handle_key catalogue (key Qubix.Key.space));
  String.iter (fun c -> ignore (Catalogue.handle_key catalogue (typed c))) "motion";
  ignore (Catalogue.handle_key catalogue (key Qubix.Key.enter));
  check "search opens a demo" (catalogue.view = Catalogue.Demo_view);
  ignore (Catalogue.handle_key catalogue (key Qubix.Key.esc));
  check "Esc returns to the query" (catalogue.view = Catalogue.Search && catalogue.query = "motion");
  let found = Catalogue.search catalogue "Focus trap" in
  check "other names" (catalogue.demos.(List.hd found).info.name = "Dialog");
  List.iter
    (fun (demo : Demo.t) ->
      let lines = Ui.line_count demo.info.use_case + Ui.line_count demo.info.keys + Ui.line_count demo.info.result in
      check ("the guide of " ^ demo.info.name ^ " fits") (lines <= 8))
    Demos.all;
  check "precedence" (Arithmetic.evaluate "(1 + 2) * 3 / 4" = Some 2.25);
  List.iter (fun text -> check text (Arithmetic.evaluate text = None)) [ ""; "1 +"; "1 / 0"; "(2"; "2)"; "abc" ];
  check "Esc on the grid quits" (Catalogue.handle_key (Catalogue.create ()) (key Qubix.Key.esc));
  print_endline "catalogue: all tests passed"
