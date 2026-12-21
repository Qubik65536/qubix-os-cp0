(* Key hints: the keys of a screen and what they do, at the bottom, and the help that lists them
   all. *)

(* others are the keys without a hint, which only the help lists. *)
type screen = { name : string; hints : (string * string) list; others : (string * string) list; pages : (int * int) option }

(* The keys of three screens, to compare. *)
let screens =
  [|
    {
      name = "Home";
      hints = [ ("ent", "open"); ("fxzc", "move"); ("spc", "find") ];
      others = [ ("1-6", "open a tile"); ("d", "quick controls") ];
      pages = Some (2, 0);
    };
    { name = "Search"; hints = [ ("ent", "open"); ("esc", "back") ]; others = [ ("ctrl+spc", "input language") ]; pages = None };
    {
      name = "An app";
      hints = [ ("ent", "act"); ("f/x", "state"); ("fn+h", "help") ];
      others = [ ("ctrl+s", "save"); ("ctrl+z", "undo") ];
      pages = None;
    };
  |]

let shown = Qubix.Tabs_state.make ()

let handle_key (key : Qubix.key) : Demo.reply =
  if key.down && Qubix.is key Qubix.Key.esc then Leave
  else begin
    if key.down && (not key.repeat) && Qubix.is key Qubix.Key.enter then Qubix.open_help ();
    ignore (Qubix.Tabs_state.handle_key shown key (Array.length screens));
    Stay
  end

let view () =
  let open Qubix.Ui in
  let screen = screens.(shown.selected) in
  hints screen.hints;
  help screen.others;
  Option.iter (fun (count, current) -> pages count current) screen.pages;
  let position = Printf.sprintf "%s  %d of %d" screen.name (shown.selected + 1) (Array.length screens) in
  column () |> padding Small |> gap Medium
  |> children
       [
         text position |> color Highlight;
         text "Z/C compares screens. Each bar is a hint bar with its own keys. Enter opens the screen's help, as Fn+H does in an app." |> wrap |> color Name;
       ]
  |> add;
  add (spacer ());
  add (text "live demo: hint bar  v" |> color Highlight |> padding Small)

let demo =
  Demo.of_view
    {
      name = "Key hints";
      category = Widgets;
      kind = Component;
      file = "key_hints";
      api = [ "ui.hints"; "ui.help"; "help.open"; "drawHintBar"; "Hint" ];
      terms = [ "hint bar" ];
      use_case = "The keys a screen answers to, so nobody has to remember them.";
      keys = "Z/C compares Home, Search and an app. Enter opens their help.";
      result = "Short key names in badges, actions beside them, page dots at the right. The help lists all.";
    }
    ~handle_key view
