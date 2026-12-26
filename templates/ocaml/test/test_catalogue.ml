(* Tests for the catalogue: page turning, search, every screen in both themes,
   and the demos that compute something; and for the Ui's wrapper, through stand-ins that note
   each call to the kit. *)

open Catalogue_app

(* What the stand-ins noted since the last read, one call to a line. *)
external notes : unit -> string = "stand_in_notes"

(* Calls the view that use_view set, as the kit does for a frame. *)
external render_view : unit -> unit = "stand_in_render_view"

let check label condition = if not condition then failwith ("failed: " ^ label)
let key ?(character = '\000') named =
  { Qubix.named; character; down = true; ctrl = false; alt = false; shift = false; fn = false; repeat = false; sym = false }
let typed character = key ~character Qubix.Key.character
let type_text catalogue text = String.iter (fun c -> ignore (Catalogue.handle_key catalogue (typed c))) text
let press catalogue named = Catalogue.handle_key catalogue (key named)
let index_of name = List.hd (List.filter (fun index -> (List.nth Demos.all index).Demo.info.name = name) (List.init (List.length Demos.all) Fun.id))

(* Leaves a demo, pressing Esc as often as it keeps Esc for itself. *)
let leave_demo catalogue = while catalogue.Catalogue.screen = Catalogue.Demo_view do ignore (press catalogue Qubix.Key.esc) done

let test_files_and_devices () =
  check "the paths of files reach the kit"
    (Qubix.config_path "tree.conf" = Some "/home/pi/.config/qubix/tree.conf"
    && Qubix.state_path "scores" = Some "/home/pi/.local/state/qubix/scores");
  let moment : Qubix.date_time = Qubix.local_time 0 in
  check "local time reaches the kit" (moment.year = 1970);
  check "no SPI device opens without the kit" (Qubix.spi_open "/dev/spidev0.1" ~mode:0 ~speed_hz:2_000_000 = None)

let test_clipboard () =
  check "a text goes to the clipboard and back" (Qubix.write_clipboard "你好" && Qubix.read_clipboard () = "你好");
  check "a text that is too long is refused"
    ((not (Qubix.write_clipboard (String.make ((256 * 1024) + 1) 'x'))) && Qubix.read_clipboard () = "你好");
  check "an empty text empties it" (Qubix.write_clipboard "" && Qubix.read_clipboard () = "")

let test_example () =
  check "the name of the tour example reaches the kit" (Qubix.example_name () = Some "camera-zoom");
  ignore (notes ());
  Qubix.example_done ();
  check "the report of the example reaches the kit" (notes () = "example done\n")

let test_help () =
  ignore (notes ());
  Qubix.Ui.help [ ("Ctrl+S", "Save"); ("Tab", "Next") ];
  Qubix.Ui.own_help ();
  Qubix.open_help ();
  check "the help gets the other keys of a screen" (notes () = "help Ctrl+S Save\nhelp Tab Next\nown help\nhelp open\n")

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
  check "search finds kit functions" (catalogue.screen = Catalogue.Demo_view && catalogue.opened = index_of "Tiles");
  leave_demo catalogue;
  check "Esc returns to the query" (catalogue.screen = Catalogue.Search && Qubix.field_text catalogue.query = "drawTile");
  ignore (press catalogue Qubix.Key.esc);
  check "Esc leaves the search" (catalogue.screen = Catalogue.Grid);
  List.iter
    (fun (query, name) ->
      match Catalogue.search catalogue query with
      | first :: _ -> check (query ^ " finds " ^ name ^ " first") (catalogue.demos.(first).info.name = name)
      | [] -> check (query ^ " finds " ^ name ^ " first") false)
    [
      ("Choices", "Radio");
      ("Toggle", "Button");
      ("Focus trap", "Dialog");
      ("Confirmation", "Dialog");
      ("ListState", "List");
      ("kit.ListState", "List");
      ("list_state", "List");
      ("LISTSTATE", "List");
      ("drawTile", "Tiles");
      ("draw_tile", "Tiles");
      ("ui.toggleSwitch", "Switch");
      ("Canvas.blendPixel", "Blending");
      ("confirmation", "Dialog");
      ("focus trap", "Dialog");
    ];
  Array.iteri
    (fun index (demo : Demo.t) ->
      List.iter (fun api -> check ("a public name finds its demo: " ^ api) (List.mem index (Catalogue.search catalogue api))) demo.info.api)
    catalogue.demos;
  let catalogue = Catalogue.create () in
  ignore (press catalogue Qubix.Key.space);
  type_text catalogue "qqq";
  ignore (press catalogue Qubix.Key.enter);
  check "an empty search opens nothing" (catalogue.screen = Catalogue.Search);
  let catalogue = Catalogue.create () in
  ignore (press catalogue Qubix.Key.space);
  ignore (Catalogue.handle_key catalogue { (key Qubix.Key.space) with repeat = true });
  check "the Space that opens search types nothing while it is held" (Qubix.field_text catalogue.query = "");
  ignore (Catalogue.handle_key catalogue { (key Qubix.Key.space) with down = false });
  ignore (press catalogue Qubix.Key.space);
  check "Space types once it was released" (Qubix.field_text catalogue.query = " ")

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
  check "a list keeps its selection across a demo" (catalogue.screen = Catalogue.List_view && catalogue.lists.(0).selected = 1);
  ignore (press catalogue Qubix.Key.enter);
  check "the same demo opens again" (catalogue.opened = opened);
  check "Esc on the grid quits" (press (Catalogue.create ()) Qubix.Key.esc)

let test_guide () =
  let catalogue = Catalogue.create () in
  Catalogue.open_demo catalogue (index_of "Slider") Catalogue.List_view;
  let states = Option.get catalogue.demos.(catalogue.opened).states in
  ignore (press catalogue Qubix.Key.help);
  type_text catalogue "c";
  check "C in the guide picks the next state" (states.current () = 1);
  type_text catalogue "ccc";
  check "the guide stops at the last state" (states.current () = Array.length states.names - 1);
  type_text catalogue "z";
  check "Z in the guide picks the previous state" (states.current () = 1);
  ignore (press catalogue Qubix.Key.esc);
  check "Esc closes the guide" (not catalogue.guide);
  type_text catalogue "fxfx";
  check "F/X are the demo's" (states.current () = 1 && catalogue.screen = Catalogue.Demo_view);
  states.pick 0;
  check "a pick goes back to the first state" (states.current () = 0);
  check "a demo that is no control has no states" (catalogue.demos.(index_of "Tiles").states = None);
  (* The kit keeps 16 fields, and each catalogue has one. *)
  Qubix.field_close catalogue.query

let test_held_keys () =
  let enter = key Qubix.Key.enter in
  let again = { enter with repeat = true } and up = { enter with down = false } in
  let held = Qubix.Held_keys.create () in
  check "no repeat or release without a press" (Qubix.Held_keys.filter held again = None && Qubix.Held_keys.filter held up = None);
  check "a press and its repeat" (Qubix.Held_keys.filter held enter <> None && Qubix.Held_keys.filter held again <> None);
  check "one key to hand over" (List.length (Qubix.Held_keys.hand_over held) = 1);
  check "a key handed over" (Qubix.Held_keys.filter held again = None && Qubix.Held_keys.filter held up = None);
  ignore (Qubix.Held_keys.filter held enter);
  ignore (Qubix.Held_keys.hand_over held);
  check "a fresh press after a lost release" (Qubix.Held_keys.filter held enter <> None);
  let catalogue = Catalogue.create () in
  ignore (press catalogue Qubix.Key.space);
  String.iter (fun c -> ignore (Catalogue.handle_key catalogue (if c = ' ' then key Qubix.Key.space else typed c))) "Hold Key";
  ignore (press catalogue Qubix.Key.enter);
  ignore (Catalogue.handle_key catalogue again);
  check "the Enter that opened a demo starts no hold" (Catalogue.tick_interval catalogue = None);
  ignore (Catalogue.handle_key catalogue up);
  ignore (press catalogue Qubix.Key.enter);
  check "a fresh Enter starts a hold" (Catalogue.tick_interval catalogue <> None);
  ignore (press catalogue Qubix.Key.help);
  ignore (Catalogue.handle_key catalogue up);
  ignore (Catalogue.handle_key catalogue { (key Qubix.Key.help) with down = false });
  ignore (press catalogue Qubix.Key.help);
  check "help ends a hold that its demo was timing" ((not catalogue.guide) && Catalogue.tick_interval catalogue = None)

let test_demos () =
  let names = List.map (fun (demo : Demo.t) -> demo.info.name) Demos.all in
  check "72 demos" (List.length Demos.all = 72);
  List.iteri
    (fun index (demo : Demo.t) ->
      let file = String.map (fun c -> if c = ' ' then '_' else Char.lowercase_ascii c) demo.info.name in
      (* The List demo can't be list.ml: that would hide OCaml's own List module. *)
      check ("the file of " ^ demo.info.name) (demo.info.file = if file = "list" then "list_screen" else file);
      check ("the name " ^ demo.info.name ^ " is unique") (not (List.mem demo.info.name (List.filteri (fun other _ -> other > index) names))))
    Demos.all;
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
    disabled = shade + 10;
    selected_fill = shade = 0;
  }

let status =
  { Qubix.battery = 82; charging = false; wifi = 3; hour = 14; minute = 7; year = 2026; month = 12; day = 18; uptime = 192; cap = 0; plugged = false; battery_unknown = false }

let test_rendering () =
  List.iter
    (fun shade ->
      let context = { Qubix.theme = theme shade; status } in
      let catalogue = Catalogue.create () in
      Array.iteri
        (fun category _ ->
          catalogue.category <- category;
          catalogue.screen <- Catalogue.Grid;
          Catalogue.render catalogue context;
          catalogue.screen <- Catalogue.List_view;
          Catalogue.render catalogue context)
        Demo.categories;
      catalogue.screen <- Catalogue.Search;
      Catalogue.render catalogue context;
      Array.iteri
        (fun index _ ->
          Catalogue.open_demo catalogue index Catalogue.List_view;
          Catalogue.render catalogue context;
          catalogue.guide <- true;
          Catalogue.render catalogue context)
        catalogue.demos)
    [ 0; 0x404040 ]

(* Whether the lines come in this order, with others between them. *)
let noted_in_order lines =
  let rec follow wanted noted =
    match (wanted, noted) with
    | [], _ -> true
    | _, [] -> false
    | line :: rest, other :: more -> if line = other then follow rest more else follow wanted more
  in
  follow lines (String.split_on_char '\n' (notes ()))

let test_builders () =
  ignore (notes ());
  Qubix.Ui.frame (fun () ->
      let open Qubix.Ui in
      let row = row () in
      let hello = text "Hello" in
      row |> gap Small |> padding_sides ~left:Large ~right:(Px 5) |> child hello |> at Top_right Tiny (Px (-3)) |> add;
      hello |> padding Medium |> color Muted |> ignore);
  check "builders take the element last and pass the scale in pixels"
    (noted_in_order
       [ "begin"; "row 0"; "text 1 Hello"; "gap 0 4"; "padding 0 0 5 0 12"; "child 0 1"; "at 0 1 2 -3"; "add 0"; "padding 1 8 8 8 8";
         "color 1 10"; "end" ]);
  Qubix.Ui.frame (fun () ->
      let open Qubix.Ui in
      let first = box () in
      let second = box () in
      column () |> children [ first; second ] |> add);
  check "children keep the order of the list" (noted_in_order [ "column 2"; "child 2 0"; "child 2 1"; "add 2"; "end" ]);
  let painted = ref None in
  Qubix.Ui.frame (fun () -> Qubix.Ui.paint (fun area _ -> painted := Some area) |> Qubix.Ui.grow |> Qubix.Ui.add);
  check "a drawing is called back with its place" (!painted = Some (Qubix.rect 1 2 3 4));
  Qubix.Ui.frame (fun () ->
      Qubix.Ui.add (Qubix.Ui.checkbox "Include" ~checked:true);
      Qubix.Ui.add (Qubix.Ui.progress 60);
      Qubix.Ui.add (Qubix.Ui.description_list [| "a" |] [| "b" |]));
  check "options default to off and none"
    (noted_in_order [ "checkbox Include 1 0 0"; "progress 60 '' 0"; "description list 1 1 -1" ]);
  Qubix.Ui.frame (fun () ->
      let open Qubix.Ui in
      text "Header" |> padding_x Medium |> padding_y Tiny |> border_bottom Highlight |> add;
      column () |> padding_top Small |> padding_right Large |> padding_bottom (Px 1) |> padding_left (Px 0) |> border_top Main |> add;
      pair ~label_width:80 ~selected:true "Wi-Fi" "3 of 4" |> add;
      list ~compact:true (Qubix.List_state.make ()) [| "a"; "b" |] |> add;
      match Qubix.bitmap_parse (String.make (24 * 25) '.') with Some icon -> bitmap icon |> add | None -> ());
  check "sides, one edge, a pair, list options and a bitmap reach the kit"
    (noted_in_order
       [ "padding_x 0 8"; "padding_y 0 2"; "border_bottom 0 2"; "padding_top 1 4"; "padding_right 1 12"; "padding_bottom 1 1";
         "padding_left 1 0"; "border_top 1 0"; "pair Wi-Fi 3 of 4 80 1"; "list 0 of 2 0 1 0 0"; "bitmap 4 1" ]);
  check "a bitmap needs 24 lines of 24" (Qubix.bitmap_parse "#" = None);
  Qubix.Ui.frame (fun () ->
      let open Qubix.Ui in
      let bitmap = Qubix.bitmap_parse (String.make (24 * 25) '.') in
      list_row (item "Pocket Timer" ~value:"Update") ~value_color:Highlight ?bitmap |> add;
      list_row (item "Files") |> add;
      tabs (Qubix.Tabs_state.make ()) [| "Browse"; "Installed"; "Updates" |] ~counts:[| 0; 0; 3 |] |> add);
  check "a row with a coloured value and a bitmap, and tabs with counts, reach the kit"
    (noted_in_order [ "list row Pocket Timer 0 2 1"; "list row Files 0 -1 -1"; "tabs 0 of 3 style 0 counts to 3" ]);
  Qubix.Ui.frame (fun () ->
      let open Qubix.Ui in
      let bitmap = Qubix.bitmap_parse (String.make (24 * 25) '.') in
      let store = item "Store" ~value:"Update" ~value_color:Highlight ?bitmap in
      list_items ~dense:true (Qubix.List_state.make ()) [| store; item "Mute" ~value:"off" |] |> add;
      list ~dense:true ~compact:true (Qubix.List_state.make ()) [| "a"; "b" |] |> add;
      list_row store ~selected:true |> add);
  check "a whole list carries coloured values and bitmaps, and dense rows"
    (noted_in_order [ "list 0 of 2 0 0 1 0"; "first item Store 2 1"; "list 0 of 2 0 1 1 0"; "list row Store 1 2 1" ]);
  Qubix.Ui.frame (fun () ->
      let open Qubix.Ui in
      let focus = { (Qubix.Tabs_state.make ()) with selected = 1 } and choices = [| "Default"; "Orange" |] in
      let body = text "Volume 70%" in
      add (accordion "Audio" ~expanded:true body ~selected:true);
      add (alert ~failed:true "Could not save" "Free 2 MB.");
      add (menu focus choices);
      add (rating 2 3);
      add (select choices 0 ~menu:focus);
      add (skeleton 6);
      add (steps [| "Account"; "Network"; "Done" |] 1 ~failed:1));
  check "the components of controls reach the kit"
    (noted_in_order
       [
         "text 0 Volume 70%";
         "accordion Audio 1 0 1 0";
         "alert Could not save Free 2 MB. 1";
         "menu 1 of 2";
         "rating 2 3 0";
         "select 0 of 2 open 1 0";
         "skeleton 6";
         "steps 1 of 3 failed 1 0";
       ]);
  Qubix.Ui.frame (fun () ->
      let open Qubix.Ui in
      let rows = list (Qubix.List_state.make ()) [| "a"; "b" |] in
      let columns = [| table_column ~title:"Track" (); table_column ~title:"Peak" ~alignment:End ~color:Highlight () |] in
      add (table columns [| [| "Bass"; "-8" |] |] ~selected:0 ~compact:true);
      add (chart [| -62; -58 |] ~low:(-80) ~high:(-40) ~cursor:1 ~style:Points);
      let details = text "Night train" in
      sheet rows details;
      let help = text "Dims" in
      popover rows help;
      let files = text "Files" in
      let preview = text "Preview" in
      add (split_view files preview ~share:30 ~stacked:true));
  check "tables, charts, layers and split views reach the kit"
    (noted_in_order
       [ "table 2 by 1 2 2 Bass 0 1 0"; "chart 2 from -80 to -40 1 1 0"; "sheet 0 3"; "popover 0 4"; "split view 5 6 30 1 0" ]);
  let seen = ref 0 in
  Qubix.Ui.use_view (fun () ->
      seen := !seen + 1;
      Qubix.Ui.title "View");
  render_view ();
  check "a view is called for each frame" (!seen = 1 && noted_in_order [ "use view"; "begin"; "title View"; "end" ]);
  Qubix.Ui.frame (fun () ->
      let open Qubix.Ui in
      add (row () |> selectable true);
      add (box () |> selectable_tile false);
      add (chart [| -50; missing_sample |] ~low:(-80) ~high:(-40) ~threshold:(-60));
      add (chart [| -50 |] ~low:(-80) ~high:(-40) ~gap:Tiny ~unlit:Icon ~guides:[| (-40, "-40"); (-60, "") |]);
      check "a part keeps its colour unless the selection is filled"
        (selected_role true Icon = Text_on_main && selected_role false Icon = Icon && title_room = 22));
  check "boxes of the app's own take the selected look, and a chart its threshold, gap, colour and guide lines"
    (noted_in_order
       [ "selectable 0 1"; "selectable_tile 1 0"; "chart 2 from -80 to -40 -1 0 0"; "threshold -60";
         "chart 1 from -80 to -40 -1 0 0"; "chart gap 2 unlit 6"; "guide -40 -40"; "guide -60 " ])

(* The small screen of docs/2-making-apps/12-cpp-rust-and-ocaml.md, as it is written there, so that it keeps compiling. *)
let rows = Qubix.List_state.make ()
let names = [| "files"; "gps"; "ssh" |]

let view () = (* OCaml: Qubix.Ui.use_view view *)
  let open Qubix.Ui in
  title "Find";
  hint "Ent" "Open";
  list ~scroll_bar:true rows names |> add;
  text "3 apps" |> color Highlight |> padding_x Small |> add

let test_documents () =
  ignore (notes ());
  Qubix.Ui.frame view;
  check "the small screen of the documents builds"
    (noted_in_order [ "title Find"; "hint Ent Open"; "list 0 of 3 1 0 0 0"; "add 0"; "text 1 3 apps"; "color 1 2"; "padding_x 1 4"; "add 1" ])

let test_states () =
  let x = typed 'x' and enter = key Qubix.Key.enter and esc = key Qubix.Key.esc in
  let list = Qubix.List_state.make ~rows:4 () in
  check "a move says where to" (Qubix.List_state.handle_key list x 3 = Some (Select 1) && list.selected = 1);
  check "Enter says which row" (Qubix.List_state.handle_key list enter 3 = Some (Confirm 1));
  check "Esc cancels" (Qubix.List_state.handle_key list esc 3 = Some Cancel);
  check "other keys do nothing" (Qubix.List_state.handle_key list (typed 'q') 3 = None);
  list.selected <- 7;
  Qubix.List_state.clamp list 3;
  check "a list clamps its selection" (list.selected = 2);
  check "a point is inside the left and top edges only"
    (Qubix.rect_contains (Qubix.rect 10 20 30 40) 10 20 && not (Qubix.rect_contains (Qubix.rect 10 20 30 40) 40 20));
  let tabs = Qubix.Tabs_state.make () in
  check "tabs move and wrap" (Qubix.Tabs_state.handle_key tabs (typed 'z') 3 = Some (Select 2) && Qubix.Tabs_state.next tabs 3 = Some (Select 0));
  tabs.disabled <- true;
  check "disabled tabs say so" (Qubix.Tabs_state.handle_key tabs x 3 = Some Disabled && tabs.selected = 0);
  check "movement keys" (Qubix.nav (typed 'f') = Some Up && Qubix.nav enter = Some Enter && Qubix.nav (typed 'q') = None)

type state = Normal | Disabled

let test_control () =
  let control = Control.make [| (Normal, "Normal"); (Disabled, "Disabled") |] in
  control.result <- "done";
  check "a release stays" (Control.handle_key { (typed 'x') with down = false } = Some Stay);
  check "Enter is the control's own" (Control.handle_key (key Qubix.Key.enter) = None && control.result = "done");
  check "a held Enter is nobody's" (Control.handle_key { (key Qubix.Key.enter) with repeat = true } = Some Stay);
  check "X is the control's own, also held"
    (Control.handle_key { (typed 'x') with repeat = true } = None && Control.state control = Normal);
  Control.select control 1;
  check "a selected state clears the result" (Control.state control = Disabled && Control.index control = 1 && control.result = "");
  Control.select control 5;
  check "a selected state stays within the states" (Control.index control = 1);
  check "the state called Disabled refuses" (Control.refused control && control.result = Control.disabled_result);
  check "Esc leaves" (Control.handle_key (key Qubix.Key.esc) = Some Leave);
  ignore (notes ());
  Qubix.Ui.frame
    (Demo.of_view (List.hd Demos.all).info ~handle_key:(fun _ -> Stay) (fun () -> Control.view control ~hints:[ ("Ent", "Act") ] (Qubix.Ui.box ())))
      .view;
  check "a view has the demo's title, the control's hints and then the frame's"
    (noted_in_order [ "begin"; "title Title Bar"; "box 0"; "hint Ent Act"; "hint Fn+H State"; "tabs 1 of 2 style 1"; "end" ])

(* A press and its release, as the keyboard sends them. *)
let tap handle (pressed : Qubix.key) =
  let reply = handle pressed in
  ignore (handle { pressed with down = false });
  reply

let test_demo_keys () =
  let enter = key Qubix.Key.enter in
  check "F/X move a column of choices, Z/C don't"
    (Control.row_step (typed 'f') = -1 && Control.row_step (typed 'x') = 1 && Control.row_step (typed 'c') = 0
    && Control.acts_on_rows enter && Control.cycle_rows 0 3 (typed 'f') = 2);
  let type_into handle text = String.iter (fun c -> ignore (tap handle (if c = ' ' then key Qubix.Key.space else typed c))) text in
  let command = Command.handle_key in
  type_into command "fx";
  check "a command query takes F and X as letters" (Qubix.field_text Command.query = "fx");
  ignore (tap command enter);
  check "no match runs nothing" (Command.control.result = "Nothing to Run");
  ignore (tap command (key Qubix.Key.backspace));
  ignore (tap command (key Qubix.Key.backspace));
  type_into command "open";
  ignore (tap command (key Qubix.Key.down));
  ignore (tap command (key Qubix.Key.down));
  ignore (tap command enter);
  check "the arrows move and Enter runs the selected command" (Command.control.result = "Ran Open Terminal");
  type_into command " f";
  ignore (tap command enter);
  check "a new letter starts again at the first match" (Command.control.result = "Ran Open Files");
  ignore (Button.handle_key enter);
  check "a save asks for ticks" (Button.tick_interval () = Some Button.tick_ms);
  ignore (Button.handle_key enter);
  check "a second Enter during a save starts none" (Button.control.result = "Busy: Enter Ignored" && !Button.started = 1);
  for _ = 1 to Button.save_ms / Button.tick_ms do
    Button.tick Button.tick_ms
  done;
  check "a finished save asks for no ticks and says how many started"
    (Button.tick_interval () = None && Button.control.result = "Saved: 1 Started");
  ignore (Button.handle_key enter);
  check "the next Enter starts another save" (!Button.started = 2);
  let total = Virtual_list.total and rows = Virtual_list.rows and list = Virtual_list.selection in
  ignore (Virtual_list.handle_key enter);
  check "Enter jumps to row 1000" (list.selected = total - 1 && Qubix.List_state.first list total = total - rows);
  ignore (Virtual_list.handle_key (typed 'z'));
  check "Z goes back a page" (list.selected = total - 1 - rows && Qubix.List_state.first list total = total - 1 - rows - (rows - 1));
  ignore (Virtual_list.handle_key (typed 'f'));
  check "F goes back a row" (list.selected = total - 2 - rows);
  ignore (notes ());
  Qubix.Ui.frame Virtual_list.view;
  check "only the four rows in view are made"
    (List.mem (Printf.sprintf "list window %d 4 of 1000 1" (total - 2 - rows)) (String.split_on_char '\n' (notes ())));
  ignore (Select.handle_key enter);
  ignore (Select.handle_key (typed 'x'));
  check "X moves an open choice" (Select.choice.selected = 1);
  check "Esc closes the choice and stays" (Select.handle_key (key Qubix.Key.esc) = Stay && (not !Select.opened) && !Select.saved = 0);
  ignore (Select.handle_key enter);
  ignore (Select.handle_key (typed 'x'));
  ignore (Select.handle_key enter);
  check "Enter saves the choice" (!Select.saved = 1);
  check "a notice shows" !Notification.shown;
  ignore (Notification.handle_key (typed 'x'));
  check "the list still moves with X while the notice shows" (Notification.focus.selected = 2 && !Notification.shown);
  let events = !App_lifecycle.events and frames = !App_lifecycle.frames in
  for _ = 1 to 5 do
    ignore (App_lifecycle.handle_key (typed 'a'))
  done;
  Qubix.Ui.frame App_lifecycle.view;
  check "a burst of keys counts as events, and one frame follows it"
    (!App_lifecycle.events = events + 5 && !App_lifecycle.frames = frames + 1 && App_lifecycle.tick_interval () = None)

let () =
  test_files_and_devices ();
  test_clipboard ();
  test_example ();
  test_help ();
  test_pages ();
  test_search ();
  test_selection ();
  test_guide ();
  test_held_keys ();
  test_demos ();
  test_rendering ();
  test_builders ();
  test_documents ();
  test_states ();
  test_control ();
  test_demo_keys ();
  print_endline "catalogue: all tests passed"
