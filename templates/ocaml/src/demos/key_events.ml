(* Key events: every press and release as the app gets it, with its modifiers. *)

let kept = 6

(* The newest event first. *)
let events = ref []

(* A key event in words, such as "down  ctrl+c". *)
let describe (key : Qubix.key) =
  let name = match Qubix.character key with Some character -> String.make 1 character | None -> Qubix.Key.name key.named in
  Printf.sprintf "%s  %s%s%s" (if key.down then "down" else "up  ") (if key.ctrl then "ctrl+" else "") (if key.alt then "alt+" else "") name

let handle_key (key : Qubix.key) : Demo.reply =
  if key.down && Qubix.is key Qubix.Key.esc then Leave
  else begin
    events := List.filteri (fun index _ -> index < kept) (key :: !events);
    Stay
  end

let view () =
  let open Qubix.Ui in
  hint "esc" "back";
  let empty = if !events = [] then [ text "Press any key. Try f x z c, then Fn with them, then Ctrl+C." |> wrap |> color Name ] else [] in
  let line index key = text (describe key) |> color (if index = 0 then Highlight else Text) in
  column () |> padding Small |> gap Medium |> children (empty @ List.mapi line !events) |> add

let demo =
  Demo.of_view
    {
      name = "Key events";
      category = Input;
      file = "key_events";
      terms = [ "KeyEvent"; "handleKey"; "modifiers"; "ctrl"; "Fn" ];
      use_case = "What an app receives for a key: the key, down or up, and Ctrl and Alt.";
      keys = "Type fxzc, then Fn with the same keys, then Ctrl+C.";
      result = "Plain letters arrive as characters, Fn+F/X/Z/C as up, down, left and right.";
    }
    ~handle_key view
