(* Key hints: the keys of a screen and what they do, at the bottom. *)

type screen = { name : string; hints : (string * string) list; pages : (int * int) option }

(* The hint bars of three screens, to compare. *)
let screens =
  [|
    { name = "Home"; hints = [ ("ent", "open"); ("fxzc", "move"); ("spc", "find") ]; pages = Some (2, 0) };
    { name = "Search"; hints = [ ("ent", "open"); ("esc", "back") ]; pages = None };
    { name = "An app"; hints = [ ("ent", "act"); ("f/x", "state"); ("fn+h", "help") ]; pages = None };
  |]

let shown = Qubix.Tabs_state.make ()

let handle_key (key : Qubix.key) : Demo.reply =
  if key.down && Qubix.is key Qubix.Key.esc then Leave
  else begin
    ignore (Qubix.Tabs_state.handle_key shown key (Array.length screens));
    Stay
  end

let view () =
  let open Qubix.Ui in
  let screen = screens.(shown.selected) in
  hints screen.hints;
  Option.iter (fun (count, current) -> pages count current) screen.pages;
  let position = Printf.sprintf "%s  %d of %d" screen.name (shown.selected + 1) (Array.length screens) in
  column () |> padding Small |> gap Medium
  |> children
       [
         text position |> color Highlight;
         text "Z/C compares screens. Each bar is a hint bar with its own keys. Esc goes back." |> wrap |> color Name;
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
      api = [ "ui.hints"; "drawHintBar"; "Hint" ];
      terms = [ "hint bar" ];
      use_case = "The keys a screen answers to, so nobody has to remember them.";
      keys = "Z/C switches between Home, Search and an app.";
      result = "Short key names in badges, actions beside them, page dots at the right end.";
    }
    ~handle_key view
