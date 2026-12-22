(* Switch: turns a setting on or off at once, with the value in words too. *)

type state = Normal | Compact | Disabled

let control = Control.make [| (Normal, "Normal"); (Compact, "Compact"); (Disabled, "Disabled") |]
(* The kit's state turns it over once for each press and gives the hint. *)
let mute = ref { (Qubix.Toggle.make false) with keys = Qubix.Bindings.relabel Qubix.Toggle.default_keys () "Switch" }

(* The guide picked another state. *)
let state_changed () = mute := { !mute with disabled = Control.disabled control }

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      let next, outcome = Qubix.Toggle.update !mute key in
      mute := next;
      (match outcome with
      | Qubix.Ignored -> ()
      | Used -> control.result <- Control.disabled_result
      | Changed -> control.result <- (if next.on then "Sound Muted" else "Sound On"));
      Stay

let view () =
  let label = if Control.state control = Compact then "" else "Mute Sound" in
  Qubix.Hint.add (Qubix.Toggle.hints !mute);
  Qubix.Ui.toggle_switch !mute.on ~label ~disabled:!mute.disabled |> Control.view control ~hints:[]

let demo =
  Demo.of_view ~states:(Control.states control ~state_changed)
    {
      name = "Switch";
      category = Actions;
      kind = Component;
      file = "switch";
      api = [ "ui.toggleSwitch"; "SwitchState" ];
      terms = [ "on off"; "setting" ];
      use_case = "Change a setting that applies at once, such as Mute in Quick Controls.";
      keys = "Enter switches.";
      result = "The word On or Off repeats the position, even in Compact.";
    }
    ~handle_key view
