(* Select: a closed field that opens a list. Esc cancels a change not yet saved. *)

type state = Normal | Short_names | Disabled

let control = Control.make [| (Normal, "Normal"); (Short_names, "Short names"); (Disabled, "Disabled") |]
let long = [| "Default"; "Orange" |]
let short = [| "Def"; "Org" |]
let saved = ref 0
let opened = ref false

(* The choice in the open list, not yet saved. *)
let choice = Qubix.Tabs_state.make ~vertical:true ()

let names () = if Control.state control = Short_names then short else long

(* While open, F/X move, Enter saves and Esc cancels; Esc doesn't leave. *)
let handle_open key =
  if Qubix.is key Qubix.Key.esc then begin
    opened := false;
    control.result <- "Cancelled"
  end
  else if Qubix.is key Qubix.Key.enter then begin
    saved := choice.selected;
    opened := false;
    control.result <- "Saved"
  end
  else ignore (Qubix.Tabs_state.handle_key choice key (Array.length long))

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if !opened then begin
    handle_open key;
    Stay
  end
  else
    match Control.handle_key key with
    | Some reply -> reply
    | None ->
        if Qubix.is key Qubix.Key.enter && not (Control.refused control) then begin
          choice.selected <- !saved;
          opened := true;
          control.result <- ""
        end;
        Stay

let view () =
  let open Qubix.Ui in
  let off = Control.disabled control in
  let hints = if !opened then [ ("f/x", "move"); ("ent", "save"); ("esc", "cancel") ] else [ ("ent", "open") ] in
  let menu = if !opened then Some choice else None in
  row () |> gap Large |> alignment Center |> disabled off
  |> children [ text "Theme" |> color Name; select (names ()) !saved ?menu ~disabled:off ]
  |> Control.view control ~hints

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Select";
      category = Fields;
      kind = Component;
      file = "select";
      api = [ "ui.select"; "TabsState" ];
      terms = [ "dropdown"; "combo box"; "picker"; "list box" ];
      use_case = "One of many choices, such as a theme.";
      keys = "Enter opens, F/X moves, Enter saves. Esc cancels while open.";
      result = "Cancelling keeps the saved choice. Esc leaves only when closed.";
    }
    ~handle_key view
