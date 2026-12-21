(* Checkbox: marks an item for inclusion. Mixed means only some of a group are on. *)

type state = Normal | Mixed | Disabled

let control = Control.make [| (Normal, "Normal"); (Mixed, "Mixed"); (Disabled, "Disabled") |]
let checked = ref false

(* Only the Mixed state starts with some of the group on. *)
let mixed = ref false

(* The guide picked another state. *)
let state_changed () = mixed := Control.state control = Mixed

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Qubix.is key Qubix.Key.enter && not (Control.refused control) then begin
        (* From mixed, Enter checks everything first. *)
        checked := !mixed || not !checked;
        mixed := false;
        control.result <- (if !checked then "Labels included" else "Labels left out")
      end;
      Stay

let view () =
  Qubix.Ui.checkbox "Include labels" ~checked:!checked ~mixed:!mixed ~disabled:(Control.disabled control)
  |> Control.view control ~hints:[ ("ent", "check") ]

let demo =
  Demo.of_view ~states:(Control.states control ~state_changed)
    {
      name = "Checkbox";
      category = Actions;
      kind = Component;
      file = "checkbox";
      api = [ "ui.checkbox" ];
      terms = [ "tick"; "mixed"; "indeterminate"; "include" ];
      use_case = "Choose items to include, such as rows to copy.";
      keys = "Enter checks or clears.";
      result = "From Mixed, Enter checks all. A switch changes a setting at once.";
    }
    ~handle_key view
