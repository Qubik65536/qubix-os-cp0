(* Modifiers: which of Ctrl and Alt came with the last key. Shift arrives as capitals. *)

let last = ref None

(* A lamp: filled while on, framed while off, as the parts of a segmented control. *)
let lamp label on =
  let open Qubix.Ui in
  let part = row () |> grow |> height row_height |> center |> child (text label) in
  if on then part |> background Main |> color Text_on_main else border Main part

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    last := Some key;
    Stay
  end

let view () =
  let open Qubix.Ui in
  hint "esc" "back";
  let key, ctrl, alt, capital =
    match !last with
    | None -> ("press a key", false, false, false)
    | Some (key : Qubix.key) -> (
        match Qubix.character key with
        | Some character -> (Printf.sprintf "key: %c" character, key.ctrl, key.alt, character >= 'A' && character <= 'Z')
        | None -> ("key: " ^ Qubix.Key.name key.named, key.ctrl, key.alt, false))
  in
  column () |> padding Small |> gap Large
  |> children
       [
         row () |> gap (Px screen_gap) |> children [ lamp "ctrl" ctrl; lamp "alt" alt; lamp "capital" capital ];
         text key |> color Name;
         text "Try Ctrl+C, Alt+X and Shift+A." |> wrap;
       ]
  |> add

let demo =
  Demo.of_view
    {
      name = "Modifiers";
      category = Input;
      file = "modifiers";
      terms = [ "ctrl"; "alt"; "shift"; "KeyEvent" ];
      use_case = "Shortcuts such as Ctrl+S check the modifier flags of a key event.";
      keys = "Press Ctrl+C, then Alt+X, then Shift+A.";
      result = "Ctrl and Alt light up. Shift has no flag: the character is a capital.";
    }
    ~handle_key view
