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
    if !opened then description_list [| "Volume"; "Key Sounds" |] [| "70%"; "On" |] else text "Volume 70%, Key Sounds On"
  in
  accordion "Audio" ~expanded:!opened body ~selected:(not off) ~disabled:off
  |> fill_width
  |> Control.view control ~hints:[ ("Ent", if !opened then "Collapse" else "Expand") ]

let demo =
  Demo.of_view ~states:(Control.states control ~state_changed)
    {
      name = "Accordion";
      category = Navigation;
      kind = Component;
      file = "accordion";
      api = [ "ui.accordion"; "ui.descriptionList" ];
      terms = [ "expand"; "collapse"; "section"; "show more" ];
      use_case = "Show details that most people skip, such as extra audio settings.";
      keys = "Enter opens or closes it.";
      result = "Closed, a summary line still shows the values.";
    }
    ~handle_key view
