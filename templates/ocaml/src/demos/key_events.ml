(* Key events: every press, repeat and release as the app gets it, with its modifiers. *)

let kept = 6

(* The newest event first. *)
let events = ref []

(* A key event in words, such as "Down  Ctrl+C". The modifiers come in the order of the event
   protocol. *)
let describe (key : Qubix.key) =
  let name = match Qubix.character key with Some character -> String.make 1 character | None -> String.capitalize_ascii (Qubix.Key.name key.named) in
  let phase = if not key.down then "Up  " else if key.repeat then "Rep " else "Down" in
  let flag on name = if on then name else "" in
  let modifiers =
    String.concat "" [ flag key.ctrl "Ctrl+"; flag key.alt "Alt+"; flag key.shift "Shift+"; flag key.sym "Sym+"; flag key.fn "Fn+" ]
  in
  Printf.sprintf "%s  %s%s" phase modifiers name

let handle_key (key : Qubix.key) : Demo.reply =
  if key.down && (not key.repeat) && Qubix.is key Qubix.Key.esc then Leave
  else begin
    events := List.filteri (fun index _ -> index < kept) (key :: !events);
    Stay
  end

let view () =
  let open Qubix.Ui in
  hint "Esc" "Back";
  let empty =
    if !events = [] then [ text "Press any key. Try F X Z C, then Fn with them, then Ctrl+C. Hold one down." |> wrap |> color Name ]
    else []
  in
  let line index key = text (describe key) |> color (if index = 0 then Highlight else Text) in
  column () |> padding Small |> gap Medium |> children (empty @ List.mapi line !events) |> add

let demo =
  Demo.of_view
    {
      name = "Key Events";
      category = Input;
      kind = Helper;
      file = "key_events";
      api = [ "KeyEvent"; "KeyEvent.is"; "NamedKey" ];
      terms = [ "handleKey"; "modifiers"; "repeat"; "release"; "ctrl"; "Fn" ];
      use_case = "See what an app gets for a key: the key, its phase and its modifiers.";
      keys = "Type fxzc, then Fn with the same keys, then Ctrl+C. Hold a key down.";
      result = "Fn+F/X/Z/C arrive as Up, Down, Left and Right. A held key repeats until it comes up.";
    }
    ~handle_key view
