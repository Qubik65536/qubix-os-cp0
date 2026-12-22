(* Description list: labels and values aligned, with long values shortened. *)

type state = Normal | Long_value | Disabled

let control = Control.make [| (Normal, "Normal"); (Long_value, "Long Value"); (Disabled, "Disabled") |]
let labels = [| "Title"; "Album"; "Length" |]
let property = Qubix.Tabs_state.make ~vertical:true ()

let values () =
  let long = Control.state control = Long_value in
  [| (if long then "A Very Long Title That Does Not Fit on This Line" else "Night Train"); "Platforms"; "3:18" |]

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Control.row_step key <> 0 && not (Control.refused control) then begin
        ignore (Qubix.Tabs_state.handle_key property key (Array.length labels));
        (* The result line shows the start of a value that the list shortens. *)
        let value = (values ()).(property.selected) in
        control.result <- (if String.length value > 24 then String.sub value 0 24 else "")
      end;
      Stay

let view () =
  let selected = if Control.disabled control then None else Some property.selected in
  Qubix.Ui.description_list labels (values ()) ?selected
  |> Qubix.Ui.fill_width
  |> Control.view control ~hints:[ ("F/X", "Select") ]

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Description List";
      category = Data;
      kind = Component;
      file = "description_list";
      api = [ "ui.descriptionList" ];
      terms = [ "properties"; "details"; "key value"; "info" ];
      use_case = "Show the named properties of one thing, such as a track.";
      keys = "F/X selects a property.";
      result = "Long values end in ... and the labels stay aligned.";
    }
    ~handle_key view
