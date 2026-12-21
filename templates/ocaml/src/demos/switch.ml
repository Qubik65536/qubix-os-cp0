(* Switch: turns a setting on or off at once, with the value in words too. *)

type state = Normal | Compact | Disabled

let control = Control.make [| (Normal, "Normal"); (Compact, "Compact"); (Disabled, "Disabled") |]
let on = ref false

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Qubix.is key Qubix.Key.enter && not (Control.refused control) then begin
        on := not !on;
        control.result <- (if !on then "Sound muted" else "Sound on")
      end;
      Stay

let view () =
  let label = if Control.state control = Compact then "" else "Mute sound" in
  Qubix.Ui.toggle_switch !on ~label ~disabled:(Control.disabled control) |> Control.view control ~hints:[ ("ent", "switch") ]

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Switch";
      category = Actions;
      kind = Component;
      file = "switch";
      api = [ "ui.toggleSwitch" ];
      terms = [ "on off"; "setting" ];
      use_case = "A setting that applies at once, such as Mute in Quick Controls.";
      keys = "Enter switches.";
      result = "The word on or off repeats the position, even in Compact.";
    }
    ~handle_key view
