(* Select: a closed field that opens a list. Esc cancels a change not yet saved. *)

let states = [| "Normal"; "Short names"; "Disabled" |]
let long = [| "Default"; "Orange" |]
let short = [| "Def"; "Org" |]
let state = ref 0
let saved = ref 0
let choice = ref 0
let opened = ref false
let result = ref ""
let names () = if !state = 1 then short else long

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if !opened then begin
    if Qubix.is key Qubix.Key.esc then begin
      opened := false;
      result := "Cancelled"
    end
    else if Qubix.is key Qubix.Key.enter then begin
      saved := !choice;
      opened := false;
      result := "Saved"
    end
    else choice := Control.cycle !choice (Array.length long) key;
    Stay
  end
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Control.change_state !state (Array.length states) key with
    | Some next ->
        state := next;
        result := ""
    | None when not (Qubix.is key Qubix.Key.enter) -> ()
    | None when !state = 2 -> result := Control.disabled_result
    | None ->
        choice := !saved;
        opened := true;
        result := "");
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  Qubix.text 40 56 "Theme" theme.name;
  Control.box theme 50 140 ((names ()).(!saved) ^ " v") ~filled:false ~muted:(!state = 2);
  if !opened then
    Array.iteri (fun index name -> Qubix.list_item (Qubix.rect 90 (78 + (index * 22)) 140 22) Qubix.Icon.none name (index = !choice)) (names ());
  let hints = if !opened then [ ("z/c", "move"); ("ent", "save"); ("esc", "cancel") ] else [ ("ent", "open") ] in
  Control.frame context ~title:"Select" ~states ~state:!state ~result:!result ~hints

let demo : Demo.t =
  {
    info =
      {
        name = "Select";
        category = Demo.Fields;
        file = "select";
        terms = [ "dropdown"; "combo box"; "picker"; "list box" ];
        use_case = "One choice from a list too long to show at once, such as a theme.";
        keys = "Enter opens, Z/C moves, Enter saves. Esc cancels while open.";
        result = "Cancelling keeps the saved choice. Esc leaves only when closed.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
