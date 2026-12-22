(* Table: rows and aligned columns, sortable without losing alignment. *)

type state = Normal | By_peak | Disabled

let control = Control.make [| (Normal, "Normal"); (By_peak, "By Peak"); (Disabled, "Disabled") |]

(* Each track: its name, peak and average. *)
let by_name = [| ("Bass", -8, -18); ("Drum", -4, -12); ("Lead", -6, -15) |]

let by_peak = [| by_name.(1); by_name.(2); by_name.(0) |]

(* Numbers line up on the right. *)
let columns =
  Qubix.Ui.[| table_column ~title:"Track" (); table_column ~title:"Peak" ~alignment:End (); table_column ~title:"Average" ~alignment:End () |]

let selected = ref 0

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Control.row_step key <> 0 && not (Control.refused control) then selected := Control.cycle_rows !selected (Array.length by_name) key;
      Stay

let view () =
  let sorted = if Control.state control = By_peak then by_peak else by_name in
  let rows = Array.map (fun (track, peak, average) -> [| track; string_of_int peak; string_of_int average |]) sorted in
  let off = Control.disabled control in
  Qubix.Ui.table columns rows ?selected:(if off then None else Some !selected) ~compact:true ~disabled:off
  |> Qubix.Ui.fill_width
  |> Control.view control ~hints:[ ("F/X", "Row") ]

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Table";
      category = Data;
      kind = Component;
      file = "table";
      api = [ "ui.table"; "TableColumn" ];
      terms = [ "columns"; "grid"; "sort"; "levels" ];
      use_case = "Show rows with several values each, such as track levels.";
      keys = "F/X selects a row.";
      result = "Numbers align on the right in both orders.";
    }
    ~handle_key view
