(* Radio: exactly one of a few choices. A new choice clears the old one. *)

type state = Normal | Two_choices | Disabled

let control = Control.make [| (Normal, "Normal"); (Two_choices, "Two choices"); (Disabled, "Disabled") |]
let units = [| "Degrees"; "Radians"; "Gradians" |]
let chosen = Qubix.Tabs_state.make ()
let count () = if Control.state control = Two_choices then 2 else Array.length units

let handle_key key : Demo.reply =
  match Control.handle_key control key with
  | Some reply ->
      (* Fewer choices keep a valid one. *)
      chosen.selected <- min chosen.selected (count () - 1);
      reply
  | None ->
      if Control.step key <> 0 && not (Control.refused control) then begin
        ignore (Qubix.Tabs_state.handle_key chosen key (count ()));
        control.result <- units.(chosen.selected)
      end;
      Stay

let view () =
  let open Qubix.Ui in
  let choice index = radio units.(index) ~chosen:(index = chosen.selected) ~disabled:(Control.disabled control) in
  column () |> gap Medium |> children (List.init (count ()) choice) |> Control.view control ~hints:[ ("z/c", "choose") ]

let demo =
  Demo.of_view
    {
      name = "Radio";
      category = Fields;
      file = "radio";
      terms = [ "Choices"; "option"; "single choice"; "radio button" ];
      use_case = "One of a few choices, all visible, such as the angle unit.";
      keys = "Z/C picks the previous or next. F/X: Normal, Two choices and Disabled.";
      result = "Exactly one is chosen. Fewer choices keep a valid one.";
    }
    ~handle_key view
