(* Key events: every press and release as the app gets it, with its modifiers. *)

let kept = 6

(* The newest event goes first. *)
let events : Qubix.key list ref = ref []

let handle_key (key : Qubix.key) : Demo.reply =
  if key.down && Qubix.is key Qubix.Key.esc then Leave
  else begin
    events := List.filteri (fun index _ -> index < kept) (key :: !events);
    Stay
  end

let describe (key : Qubix.key) =
  let state = if key.down then "down" else "up  " in
  let ctrl = if key.ctrl then "ctrl+" else "" and alt = if key.alt then "alt+" else "" in
  let name = match Qubix.character key with Some character -> String.make 1 character | None -> Qubix.Key.name key.named in
  Printf.sprintf "%s  %s%s%s" state ctrl alt name

let render (context : Qubix.context) =
  let theme = context.theme in
  Qubix.title_bar "key events";
  if !events = [] then ignore (Ui.paragraph 30 "Press any key. Try f x z c, then Fn with them, then Ctrl+C." theme.name);
  List.iteri
    (fun index key -> Qubix.text Ui.left (28 + (index * 20)) (describe key) (if index = 0 then theme.highlight else theme.text))
    !events;
  Qubix.hint_bar [ ("esc", "back") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "Key events";
        category = Demo.Input;
        file = "key_events";
        terms = [ "KeyEvent"; "handleKey"; "modifiers"; "ctrl"; "Fn" ];
        use_case = "What an app receives for a key: the key, down or up, and Ctrl and Alt.";
        keys = "Type fxzc, then Fn with the same keys, then Ctrl+C.";
        result = "Plain letters arrive as characters, Fn+F/X/Z/C as up, down, left and right.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
