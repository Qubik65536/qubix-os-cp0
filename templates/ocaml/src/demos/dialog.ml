(* Dialog: a question that keeps the focus until it is answered. *)

let states = [| "Normal"; "Three keys"; "Disabled" |]
let state = ref 0
let focus = ref 0
let answered = ref false
let result = ref ""
let choices () = if !state = 1 then [| "Cancel"; "Save"; "Discard" |] else [| "Cancel"; "Discard" |]

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then
    (* Esc first answers Cancel. Only a closed dialog lets Esc leave. *)
    if !answered then Leave
    else begin
      answered := true;
      result := "Cancelled: edits kept. Focus back on Editor.";
      Stay
    end
  else begin
    (match Control.change_state !state (Array.length states) key with
    | Some next ->
        state := next;
        focus := 0;
        answered := false;
        result := ""
    | None when !answered ->
        if Qubix.is key Qubix.Key.enter then begin
          answered := false;
          result := ""
        end
    | None when not (Control.acts key) -> ()
    | None when !state = 2 -> result := Control.disabled_result
    | None ->
        (* Z/C stays inside the dialog: it wraps instead of leaving. *)
        focus := Control.cycle !focus (Array.length (choices ())) key;
        if Qubix.is key Qubix.Key.enter then begin
          answered := true;
          result := "Chose " ^ (choices ()).(!focus)
        end);
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  Qubix.text Ui.left 50 "Editor: notes.txt (changed)" theme.text;
  if not !answered then begin
    let rect = Qubix.rect 30 62 260 60 in
    Qubix.fill rect theme.tile;
    Qubix.stroke rect 1 theme.main;
    Qubix.text 42 70 "Discard your edits?" theme.name;
    let width = 236 / Array.length (choices ()) in
    Array.iteri
      (fun index choice ->
        let button = Qubix.rect (42 + (index * width)) 92 (width - 6) 20 in
        let chosen = index = !focus && !state <> 2 in
        Qubix.fill button (if chosen then theme.main else theme.background);
        Qubix.text (button.x + ((button.w - Qubix.text_width choice) / 2)) 98 choice (if chosen then theme.text_on_main else theme.text))
      (choices ())
  end;
  let hints = if !answered then [ ("ent", "ask again"); ("esc", "back") ] else [ ("z/c", "move"); ("ent", "choose"); ("esc", "cancel") ] in
  Control.frame context ~title:"Dialog" ~states ~state:!state ~result:!result ~hints

let demo : Demo.t =
  {
    info =
      {
        name = "Dialog";
        category = Demo.Views;
        file = "dialog";
        terms = [ "Confirmation"; "Focus trap"; "modal"; "question"; "discard" ];
        use_case = "A question that must be answered first, such as discarding edits.";
        keys = "Z/C moves inside it, Enter chooses, Esc cancels. F/X: Normal, Three keys.";
        result = "Focus cannot leave the dialog. Cancel keeps the edits.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
