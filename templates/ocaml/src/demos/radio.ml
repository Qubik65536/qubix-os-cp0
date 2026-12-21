(* Radio: exactly one of a few choices. A new choice clears the old one. *)

type state = Normal | Two_choices | Disabled

let control = Control.make [| (Normal, "Normal"); (Two_choices, "Two choices"); (Disabled, "Disabled") |]
let units = [| "Degrees"; "Radians"; "Gradians" |]
(* The kit's state moves the choice with F/X, and refuses while it is disabled. *)
let chosen = Qubix.Tabs_state.make ~vertical:true ()
let count () = if Control.state control = Two_choices then 2 else Array.length units

(* The guide picked another state. *)
let state_changed () =
  (* Fewer choices keep a valid one. *)
  chosen.selected <- min chosen.selected (count () - 1);
  chosen.disabled <- Control.disabled control

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      (match Qubix.Tabs_state.handle_key chosen key (count ()) with
      | Some (Select index) -> control.result <- units.(index)
      | Some Disabled -> control.result <- Control.disabled_result
      | None -> ());
      Stay

let view () =
  let open Qubix.Ui in
  let choice index = radio units.(index) ~chosen:(index = chosen.selected) ~disabled:chosen.disabled in
  column () |> gap Medium |> children (List.init (count ()) choice) |> Control.view control ~hints:[ ("f/x", "choose") ]

let demo =
  Demo.of_view ~states:(Control.states control ~state_changed)
    {
      name = "Radio";
      category = Fields;
      kind = Component;
      file = "radio";
      api = [ "ui.radio"; "TabsState" ];
      terms = [ "Choices"; "option"; "single choice"; "radio button" ];
      use_case = "One of a few choices, all visible, such as the angle unit.";
      keys = "F/X picks the one above or below.";
      result = "Exactly one is chosen. Fewer choices keep a valid one.";
    }
    ~handle_key view
