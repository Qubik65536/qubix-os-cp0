(* Sheet: details that slide over a list, leaving a strip of it visible. *)

type state = Normal | Expanded | Disabled

let control = Control.make [| (Normal, "Normal"); (Expanded, "Expanded"); (Disabled, "Disabled") |]
let tracks = [| "Night Train"; "Harbour Lights"; "Slow River" |]

(* The details are those of the first track, which stays selected. *)
let first_track = Qubix.List_state.make ()

let opened = ref false

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then
    if not !opened then Leave
    else begin
      opened := false;
      control.result <- "Closed";
      Stay
    end
  else
    match Control.handle_key key with
    | Some reply -> reply
    | None ->
        if Qubix.is key Qubix.Key.enter && not (Control.refused control) then begin
          opened := not !opened;
          control.result <- (if !opened then "Details Open" else "Closed")
        end;
        Stay

let view () =
  let open Qubix.Ui in
  let shown = list first_track tracks ~disabled:(Control.disabled control) |> fill_width in
  Control.view control ~hints:[ ("Ent", if !opened then "Close" else "Details") ] shown;
  (* Expanded shows more, so it covers more of the list. *)
  if !opened then
    column () |> gap Medium
    |> children
         (text "Night Train  3:18  FLAC"
         :: (if Control.state control = Expanded then [ text "Album: Platforms, 2024" |> color Text ] else []))
    |> sheet shown

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Sheet";
      category = Views;
      kind = Component;
      file = "sheet";
      api = [ "ui.sheet"; "ui.list" ];
      terms = [ "bottom sheet"; "details"; "drawer"; "panel" ];
      use_case = "Show details of one item, such as a track, without leaving the list.";
      keys = "Enter opens or closes; Esc closes.";
      result = "A strip of the list always stays visible above it.";
    }
    ~handle_key view
