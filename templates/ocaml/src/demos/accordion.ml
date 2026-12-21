(* Accordion: a section that opens for details and closes to a summary. *)

type state = Normal | Details | Disabled

let control = Control.make [| (Normal, "Normal"); (Details, "Details"); (Disabled, "Disabled") |]
let opened = ref false

(* The guide picked another state. *)
let state_changed () = opened := Control.state control = Details

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Qubix.is key Qubix.Key.enter && not (Control.refused control) then begin
        opened := not !opened;
        control.result <- (if !opened then "Expanded" else "Collapsed")
      end;
      Stay

let view () =
  let open Qubix.Ui in
  let off = Control.disabled control in
  (* Closed, a summary line still shows the values. *)
  let body =
    if !opened then description_list [| "Volume"; "Key sounds" |] [| "70%"; "on" |] else text "Volume 70%, key sounds on"
  in
  accordion "Audio" ~expanded:!opened body ~selected:(not off) ~disabled:off
  |> fill_width
  |> Control.view control ~hints:[ ("ent", if !opened then "collapse" else "expand") ]

let demo =
  Demo.of_view ~states:(Control.states control ~state_changed)
    {
      name = "Accordion";
      category = Navigation;
      kind = Component;
      file = "accordion";
      api = [ "ui.accordion"; "ui.descriptionList" ];
      terms = [ "expand"; "collapse"; "section"; "show more" ];
      use_case = "Details that most people skip, such as extra audio settings.";
      keys = "Enter opens or closes.";
      result = "Closed, a summary line still shows the values.";
    }
    ~handle_key view
