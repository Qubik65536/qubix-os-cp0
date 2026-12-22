(* Modifiers: which of Ctrl, Alt, Shift, Sym and Fn came with the last key, and whether it repeats
   because it is held. *)

let last = ref None

(* A lamp: filled while on, framed while off, as the parts of a segmented control. *)
let lamp label on =
  let open Qubix.Ui in
  let part = row () |> grow |> height row_height |> center |> child (text label) in
  if on then part |> background Main |> color Text_on_main else border Main part

(* Presses and repeats show; a release would turn the lamps off before you could read them. *)
let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc && not key.repeat then Leave
  else begin
    last := Some key;
    Stay
  end

let view () =
  let open Qubix.Ui in
  hint "Esc" "Back";
  (* Before the first key every lamp is off. *)
  let on flag = match !last with Some key -> flag key | None -> false in
  let key =
    match !last with
    | None -> "Press a key."
    | Some (key : Qubix.key) -> (
        let held = if key.repeat then "  Held" else "" in
        match Qubix.character key with
        | Some character -> Printf.sprintf "Key: %c%s" character held
        | None -> "Key: " ^ String.capitalize_ascii (Qubix.Key.name key.named) ^ held)
  in
  column () |> padding Small |> gap Large
  |> children
       [
         row () |> gap (Px screen_gap)
         |> children
              [
                lamp "Ctrl" (on (fun key -> key.ctrl));
                lamp "Alt" (on (fun key -> key.alt));
                lamp "Shift" (on (fun key -> key.shift));
                lamp "Sym" (on (fun key -> key.sym));
                lamp "Fn" (on (fun key -> key.fn));
              ];
         text key |> color Name;
         text "Try Ctrl+C, Alt+X, Shift+A, Sym+1 and Fn+Space. Hold one down." |> wrap;
       ]
  |> add

let demo =
  Demo.of_view
    {
      name = "Modifiers";
      category = Input;
      kind = Helper;
      file = "modifiers";
      api = [ "KeyEvent" ];
      terms = [ "ctrl"; "alt"; "shift"; "sym"; "fn" ];
      use_case = "Shortcuts such as Ctrl+S check the modifier flags of a key event.";
      keys = "Press Ctrl+C, Alt+X, Shift+A, Sym+1 and Fn+Space, then hold a key.";
      result = "Each modifier lights with its key. Shift+A is a capital A, Sym+1 is !. A held key says Held.";
    }
    ~handle_key view
