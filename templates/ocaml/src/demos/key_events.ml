(* Key events: every press, repeat and release as the app gets it, with its modifiers. *)

let kept = 6

(* The newest event first. *)
let events = ref []

(* A key event in words, such as "down  ctrl+c". The modifiers come in the order of the event
   protocol. *)
let describe (key : Qubix.key) =
  let name = match Qubix.character key with Some character -> String.make 1 character | None -> Qubix.Key.name key.named in
  let phase = if not key.down then "up  " else if key.repeat then "rep " else "down" in
  let flag on name = if on then name else "" in
  let modifiers =
    String.concat "" [ flag key.ctrl "ctrl+"; flag key.alt "alt+"; flag key.shift "shift+"; flag key.sym "sym+"; flag key.fn "fn+" ]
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
  hint "esc" "back";
  let empty =
    if !events = [] then [ text "Press any key. Try f x z c, then Fn with them, then Ctrl+C. Hold one down." |> wrap |> color Name ]
    else []
  in
  let line index key = text (describe key) |> color (if index = 0 then Highlight else Text) in
  column () |> padding Small |> gap Medium |> children (empty @ List.mapi line !events) |> add

let demo =
  Demo.of_view
    {
      name = "Key events";
      category = Input;
      kind = Helper;
      file = "key_events";
      api = [ "KeyEvent"; "KeyEvent.is"; "NamedKey" ];
      terms = [ "handleKey"; "modifiers"; "repeat"; "release"; "ctrl"; "Fn" ];
      use_case = "What an app gets for a key: the key, its phase and its modifiers.";
      keys = "Type fxzc, then Fn with the same keys, then Ctrl+C. Hold a key down.";
      result = "Fn+F/X/Z/C arrive as up, down, left and right. A held key repeats until it comes up.";
    }
    ~handle_key view
