(* Key hints: the keys of a screen and what they do, at the bottom. *)

let screens =
  [|
    ("Home", [ ("ent", "open"); ("fxzc", "move"); ("spc", "find") ], 2);
    ("Search", [ ("ent", "open"); ("esc", "back") ], 0);
    ("An app", [ ("ent", "act"); ("f/x", "state"); ("fn+h", "help") ], 0);
  |]

let shown = ref 0

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    let count = Array.length screens in
    (match Ui.direction key with
    | Some Ui.Left -> shown := (!shown + count - 1) mod count
    | Some Ui.Right -> shown := (!shown + 1) mod count
    | _ -> ());
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  let name, hints, pages = screens.(!shown) in
  Qubix.title_bar "key hints";
  Qubix.text Ui.left 30 (Printf.sprintf "%s  %d of %d" name (!shown + 1) (Array.length screens)) theme.highlight;
  ignore (Ui.paragraph 52 "Z/C compares screens. Each bar is a hint bar with its own keys. Esc goes back." theme.name);
  Qubix.text Ui.left 138 "live demo: hint bar  v" theme.highlight;
  Qubix.hint_bar hints pages 0

let demo : Demo.t =
  {
    info =
      {
        name = "Key hints";
        category = Demo.Widgets;
        file = "key_hints";
        terms = [ "drawHintBar"; "hint bar"; "Hint" ];
        use_case = "The keys a screen answers to, so nobody has to remember them.";
        keys = "Z/C switches between Home, Search and an app.";
        result = "Short key names in badges, actions beside them, page dots at the right end.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
