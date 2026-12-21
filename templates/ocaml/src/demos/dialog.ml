(* Dialog: a question that keeps the focus until it is answered. *)

type state = Normal | Three_keys | Disabled

let control = Control.make [| (Normal, "Normal"); (Three_keys, "Three keys"); (Disabled, "Disabled") |]
let two = [| "Cancel"; "Discard" |]
let three = [| "Cancel"; "Save"; "Discard" |]
let focus = Qubix.Tabs_state.make ()
let answered = ref false
let answers () = if Control.state control = Three_keys then three else two

(* The guide picked another state. *)
let state_changed () =
  focus.selected <- 0;
  focus.disabled <- Control.disabled control;
  answered := false

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then
    (* Esc first answers Cancel. Only a closed dialog lets Esc leave. *)
    if !answered then Leave
    else begin
      answered := true;
      focus.selected <- 0;
      control.result <- "Cancelled: edits kept";
      Stay
    end
  else
    match Control.handle_key key with
    | Some reply -> reply
    | None ->
        if !answered then begin
          if Qubix.is key Qubix.Key.enter then begin
            answered := false;
            control.result <- ""
          end
        end
        else if Control.acts key && not (Control.refused control) then begin
          (* Z/C stays inside the dialog: it wraps instead of leaving. *)
          ignore (Qubix.Tabs_state.handle_key focus key (Array.length (answers ())));
          if Qubix.is key Qubix.Key.enter then begin
            answered := true;
            control.result <- "Chose " ^ (answers ()).(focus.selected)
          end
        end;
        Stay

let view () =
  let open Qubix.Ui in
  let hints =
    if !answered then [ ("ent", "ask again"); ("esc", "back") ] else [ ("z/c", "move"); ("ent", "choose"); ("esc", "cancel") ]
  in
  (* The question covers the editor until it is answered. Then the focus is back on the editor's
     file, which shows whether the edits were kept. *)
  if not !answered then dialog "Discard your edits?" (answers ()) focus;
  let discarded = (answers ()).(focus.selected) = "Discard" in
  let editor = if !answered then [ list_row (item "notes.txt" ~value:(if discarded then "as saved" else "changed")) ~selected:true ] else [] in
  column () |> fill_width |> fill_height |> children editor |> Control.view control ~hints

let demo =
  Demo.of_view ~states:(Control.states control ~state_changed)
    {
      name = "Dialog";
      category = Views;
      kind = Component;
      file = "dialog";
      api = [ "ui.dialog"; "TabsState" ];
      terms = [ "Confirmation"; "Focus trap"; "modal"; "question"; "discard" ];
      use_case = "A question that must be answered first, such as discarding edits.";
      keys = "Z/C moves inside it, Enter chooses, Esc cancels.";
      result = "Cancel keeps the edits and the focus.";
    }
    ~handle_key view
