(* Alert: a notice that stays until dismissed, and says what to do next. *)

let states = [| "Normal"; "Error"; "Disabled" |]
let state = ref 0
let shown = ref true
let result = ref ""

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Control.change_state !state (Array.length states) key with
    | Some next ->
        state := next;
        shown := true;
        result := ""
    | None when not (Qubix.is key Qubix.Key.enter) -> ()
    | None when !state = 2 -> result := Control.disabled_result
    | None ->
        shown := not !shown;
        result := if !shown then "" else "Dismissed. Enter shows it again.");
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  let error = !state = 1 in
  if !shown then begin
    let rect = Qubix.rect 20 50 280 60 in
    Qubix.fill rect theme.tile;
    Qubix.fill (Qubix.rect rect.x rect.y 4 rect.h) (if error then theme.highlight else theme.main);
    Qubix.text 32 58 (if error then "Could not save" else "Storage almost full") theme.name;
    Qubix.text_in Qubix.Small 32 78 (if error then "Free 2 MB, then press Enter to retry." else "12 MB left. Old recordings use most.") theme.text;
    Qubix.text_in Qubix.Small 32 94 "Enter dismisses" theme.text
  end;
  Control.frame context ~title:"Alert" ~states ~state:!state ~result:!result ~hints:[ ("ent", "dismiss") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Alert";
        category = Demo.Feedback;
        file = "alert";
        terms = [ "warning"; "error"; "notice" ];
        use_case = "Something needs attention, such as a failed save.";
        keys = "Enter dismisses or shows it. F/X: Normal, Error and Disabled.";
        result = "The error says what to do to retry, not only what failed.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
