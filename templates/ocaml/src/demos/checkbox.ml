(* Checkbox: marks an item for inclusion. Mixed means only some of a group are on. *)

type state = Normal | Mixed | Disabled

let control = Control.make [| (Normal, "Normal"); (Mixed, "Mixed"); (Disabled, "Disabled") |]
(* The kit's state turns it over once for each press and gives the hint. *)
let labels = ref { (Qubix.Toggle.make false) with keys = Qubix.Bindings.relabel Qubix.Toggle.default_keys () "check" }

(* Only the Mixed state starts with some of the group on. *)
let mixed = ref false

(* The guide picked another state. *)
let state_changed () =
  mixed := Control.state control = Mixed;
  labels := { !labels with disabled = Control.disabled control }

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      let next, outcome = Qubix.Toggle.update !labels key in
      (match outcome with
      | Qubix.Ignored -> ()
      | Used -> control.result <- Control.disabled_result
      | Changed ->
          (* From mixed, Enter checks everything first. *)
          let checked = !mixed || next.on in
          labels := { next with on = checked };
          mixed := false;
          control.result <- (if checked then "Labels included" else "Labels left out"));
      Stay

let view () =
  Qubix.Hint.add (Qubix.Toggle.hints !labels);
  Qubix.Ui.checkbox "Include labels" ~checked:!labels.on ~mixed:!mixed ~disabled:!labels.disabled |> Control.view control ~hints:[]

let demo =
  Demo.of_view ~states:(Control.states control ~state_changed)
    {
      name = "Checkbox";
      category = Actions;
      kind = Component;
      file = "checkbox";
      api = [ "ui.checkbox"; "CheckboxState" ];
      terms = [ "tick"; "mixed"; "indeterminate"; "include" ];
      use_case = "Choose items to include, such as rows to copy.";
      keys = "Enter checks or clears.";
      result = "From Mixed, Enter checks all. A switch changes a setting at once.";
    }
    ~handle_key view
